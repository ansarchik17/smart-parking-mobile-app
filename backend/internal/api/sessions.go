package api

import (
	"context"
	"log/slog"
	"time"

	"github.com/jackc/pgx/v5"

	"github.com/ansarchik17/smart-parking-mobile-app/backend/internal/rules"
)

// States of a parking session (architecture, section 7).
const (
	stateOpen            = "open"
	stateAwaitingPayment = "awaiting_payment"
	statePaid            = "paid"
	statePaymentFailed   = "payment_failed"
	stateNeedsReview     = "needs_review"
	stateClosed          = "closed"

	// activeStates is used in SQL. The unique indexes have the same condition.
	activeStates = `('open', 'awaiting_payment', 'payment_failed')`
)

const (
	entryByPlate = "plate"
	entryByApp   = "app"

	barrierPaid     = "paid"
	barrierOperator = "operator"

	// The exit camera can read the same car again while it is leaving.
	repeatedReadWindow = 5 * time.Minute
	// After this time an open session is shown as "entry without exit" (FR-36).
	noExitAfter = 24 * time.Hour
)

type tariff struct {
	ID           int
	PricePerHour int
	GraceMinutes int
}

func (t tariff) out() tariffOut { return tariffOut{t.PricePerHour, t.GraceMinutes} }

func currentTariff(ctx context.Context, q querier, parkingID int, at time.Time) (tariff, error) {
	var t tariff
	err := q.QueryRow(ctx, `
		SELECT id, price_per_hour, rounding_grace_min FROM tariff
		WHERE parking_id = $1 AND valid_from <= $2
		ORDER BY valid_from DESC, id DESC LIMIT 1`, parkingID, at,
	).Scan(&t.ID, &t.PricePerHour, &t.GraceMinutes)
	return t, err
}

type session struct {
	ID          int
	ParkingID   int
	DriverID    *int
	Plate       *string
	EntryMethod string
	EntryAt     *time.Time
	ExitAt      *time.Time
	DurationMin *int
	Amount      *int
	State       string
	ClosedAt    *time.Time
	Tariff      tariff
}

func (s *session) active() bool {
	return s.State == stateOpen || s.State == stateAwaitingPayment || s.State == statePaymentFailed
}

type sessionOut struct {
	SessionID   int        `json:"session_id"`
	State       string     `json:"state"`
	Plate       *string    `json:"plate"`
	EntryMode   string     `json:"entry_mode"`
	EntryAt     *time.Time `json:"entry_at"`
	ExitAt      *time.Time `json:"exit_at"`
	DurationMin *int       `json:"duration_min"`
	Amount      *int       `json:"amount"`
	Tariff      tariffOut  `json:"tariff"`
}

func (s *session) out() sessionOut {
	return sessionOut{
		s.ID, s.State, s.Plate, s.EntryMethod, s.EntryAt, s.ExitAt, s.DurationMin, s.Amount,
		s.Tariff.out(),
	}
}

// operatorSessionOut also says why the operator should look at the session.
type operatorSessionOut struct {
	sessionOut
	Problem *string `json:"problem"`
}

func (s *session) operatorOut(now time.Time) operatorSessionOut {
	problem := ""
	switch {
	case s.State == stateNeedsReview && s.Plate == nil:
		problem = "plate_not_recognized"
	case s.State == stateNeedsReview:
		problem = "no_entry"
	case s.State == statePaymentFailed:
		problem = "payment_failed"
	case s.State == stateOpen && now.Sub(*s.EntryAt) > noExitAfter:
		problem = "no_exit"
	default:
		return operatorSessionOut{s.out(), nil}
	}
	return operatorSessionOut{s.out(), &problem}
}

const selectSession = `
	SELECT ps.id, ps.parking_id, ps.driver_id, ps.plate, ps.entry_method, ps.entry_at,
	       ps.exit_at, ps.duration_min, ps.amount, ps.state, ps.closed_at,
	       t.id, t.price_per_hour, t.rounding_grace_min
	FROM parking_session ps JOIN tariff t ON t.id = ps.tariff_id `

const lockSession = ` FOR UPDATE OF ps`

func scanSession(row pgx.CollectableRow) (*session, error) {
	var s session
	err := row.Scan(&s.ID, &s.ParkingID, &s.DriverID, &s.Plate, &s.EntryMethod, &s.EntryAt,
		&s.ExitAt, &s.DurationMin, &s.Amount, &s.State, &s.ClosedAt,
		&s.Tariff.ID, &s.Tariff.PricePerHour, &s.Tariff.GraceMinutes)
	return &s, err
}

func listSessions(ctx context.Context, q querier, rest string, args ...any) ([]*session, error) {
	rows, err := q.Query(ctx, selectSession+rest, args...)
	if err != nil {
		return nil, err
	}
	return pgx.CollectRows(rows, scanSession)
}

// findSession returns the first session or nil.
func findSession(ctx context.Context, q querier, rest string, args ...any) (*session, error) {
	rows, err := q.Query(ctx, selectSession+rest, args...)
	if err != nil {
		return nil, err
	}
	s, err := pgx.CollectOneRow(rows, scanSession)
	return orNil(s, err)
}

func activeByDriver(ctx context.Context, q querier, driverID int) (*session, error) {
	return findSession(ctx, q, `WHERE ps.driver_id = $1 AND ps.state IN `+activeStates, driverID)
}

func lockActiveByPlate(ctx context.Context, tx pgx.Tx, plate string) (*session, error) {
	return findSession(ctx, tx,
		`WHERE ps.plate = $1 AND ps.state IN `+activeStates+lockSession, plate)
}

// currentSession is the driver's newest session, until the car has left.
func currentSession(ctx context.Context, q querier, driverID int) (*session, error) {
	s, err := findSession(ctx, q, `WHERE ps.driver_id = $1 ORDER BY ps.id DESC LIMIT 1`, driverID)
	if err != nil || s == nil || s.State == stateClosed {
		return nil, err
	}
	return s, nil
}

// insertSession fills in the id and the tariff of the moment.
func insertSession(ctx context.Context, tx pgx.Tx, s *session) error {
	at := s.EntryAt
	if at == nil {
		at = s.ExitAt
	}
	var err error
	if s.Tariff, err = currentTariff(ctx, tx, s.ParkingID, *at); err != nil {
		return err
	}
	return tx.QueryRow(ctx, `
		INSERT INTO parking_session
			(parking_id, driver_id, plate, entry_method, entry_at, exit_at, tariff_id, state)
		VALUES ($1, $2, $3, $4, $5, $6, $7, $8) RETURNING id`,
		s.ParkingID, s.DriverID, s.Plate, s.EntryMethod, s.EntryAt, s.ExitAt, s.Tariff.ID, s.State,
	).Scan(&s.ID)
}

func updateSession(ctx context.Context, tx pgx.Tx, s *session) error {
	_, err := tx.Exec(ctx, `
		UPDATE parking_session
		SET driver_id = $2, plate = $3, exit_at = $4, duration_min = $5, amount = $6,
		    state = $7, closed_at = $8
		WHERE id = $1`,
		s.ID, s.DriverID, s.Plate, s.ExitAt, s.DurationMin, s.Amount, s.State, s.ClosedAt)
	return err
}

// allowExit is the only way to open the barrier. A real barrier would get its command here.
func allowExit(
	ctx context.Context, tx pgx.Tx, s *session, reason string, at time.Time, userID *int,
) error {
	s.State = statePaid
	if err := updateSession(ctx, tx, s); err != nil {
		return err
	}
	_, err := tx.Exec(ctx, `
		INSERT INTO barrier_event (session_id, reason, user_id, created_at)
		VALUES ($1, $2, $3, $4)`, s.ID, reason, userID, at)
	return err
}

// recordExit calculates the amount, once. A free stay needs no payment.
func recordExit(ctx context.Context, tx pgx.Tx, s *session, at time.Time) error {
	minutes := rules.Minutes(*s.EntryAt, at)
	amount := rules.Amount(minutes, s.Tariff.PricePerHour, s.Tariff.GraceMinutes)
	s.ExitAt, s.DurationMin, s.Amount = &at, &minutes, &amount
	if amount == 0 {
		return allowExit(ctx, tx, s, barrierPaid, at, nil)
	}
	s.State = stateAwaitingPayment
	return updateSession(ctx, tx, s)
}

func driverOfPlate(ctx context.Context, q querier, plate string) (*int, error) {
	var id int
	return orNil(&id, q.QueryRow(ctx,
		`SELECT driver_id FROM vehicle WHERE plate = $1`, plate).Scan(&id))
}

// vehicleEntered returns the new session, or nil if the car is already inside.
// The plate is nil if the camera could not read it.
func vehicleEntered(
	ctx context.Context, tx pgx.Tx, p *parking, plate *string, at time.Time,
) (*session, error) {
	s := &session{
		ParkingID: p.ID, Plate: plate, EntryMethod: entryByPlate, EntryAt: &at,
		State: stateNeedsReview, // A case for the operator (FR-29).
	}
	if plate != nil {
		inside, err := lockActiveByPlate(ctx, tx, *plate)
		if err != nil || inside != nil {
			return nil, err
		}
		if s.DriverID, err = driverOfPlate(ctx, tx, *plate); err != nil {
			return nil, err
		}
		s.State = stateOpen
	}
	return s, insertSession(ctx, tx, s)
}

// vehicleAtExit returns the changed session, or nil if nothing changed.
func vehicleAtExit(
	ctx context.Context, tx pgx.Tx, p *parking, plate *string, at time.Time,
) (*session, error) {
	if plate != nil {
		active, err := lockActiveByPlate(ctx, tx, *plate)
		if err != nil {
			return nil, err
		}
		if active != nil && active.State != stateOpen {
			return nil, nil // Still at the barrier, not paid yet.
		}
		if active != nil && !active.EntryAt.After(at) {
			return active, recordExit(ctx, tx, active, at)
		}
		last, err := findSession(ctx, tx, `
			WHERE ps.plate = $1 AND ps.parking_id = $2
			ORDER BY ps.id DESC LIMIT 1`+lockSession, *plate, p.ID)
		if err != nil {
			return nil, err
		}
		if last != nil && last.State == statePaid {
			last.State, last.ClosedAt = stateClosed, &at
			return last, updateSession(ctx, tx, last)
		}
		if last != nil && (last.State == stateClosed || last.State == stateNeedsReview) {
			handledAt := last.ClosedAt
			if handledAt == nil {
				handledAt = last.ExitAt
			}
			if handledAt != nil && at.Sub(*handledAt).Abs() <= repeatedReadWindow {
				return nil, nil
			}
		}
	}
	// Not linked to a driver until the operator decides (FR-29).
	s := &session{
		ParkingID: p.ID, Plate: plate, EntryMethod: entryByPlate, ExitAt: &at,
		State: stateNeedsReview,
	}
	return s, insertSession(ctx, tx, s)
}

// Live channels

type sessionMessage struct {
	Type       string      `json:"type"`
	ServerTime time.Time   `json:"server_time"`
	Session    *sessionOut `json:"session"`
}

func driverMessage(ctx context.Context, q querier, driverID int) (*sessionMessage, error) {
	s, err := currentSession(ctx, q, driverID)
	if err != nil {
		return nil, err
	}
	message := &sessionMessage{Type: "session", ServerTime: now()}
	if s != nil {
		out := s.out()
		message.Session = &out
	}
	return message, nil
}

type operatorMessage struct {
	Type       string               `json:"type"`
	ServerTime time.Time            `json:"server_time"`
	Sessions   []operatorSessionOut `json:"sessions"`
}

type barrierMessage struct {
	Type      string  `json:"type"`
	SessionID int     `json:"session_id"`
	Plate     *string `json:"plate"`
	State     string  `json:"state"`
}

func unfinishedSessions(ctx context.Context, q querier, parkingID int) (*operatorMessage, error) {
	list, err := listSessions(ctx, q, `
		WHERE ps.parking_id = $1
		  AND ps.state IN ('open', 'awaiting_payment', 'payment_failed', 'needs_review')
		ORDER BY ps.id DESC`, parkingID)
	if err != nil {
		return nil, err
	}
	message := &operatorMessage{"sessions", now(), []operatorSessionOut{}}
	for _, s := range list {
		message.Sessions = append(message.Sessions, s.operatorOut(message.ServerTime))
	}
	return message, nil
}

func (s *Server) publishToDriver(ctx context.Context, driverID int) {
	// The change is saved already, so tell others even if this client has left.
	ctx = context.WithoutCancel(ctx)
	if !s.hub.hasSubscribers(driverTopic(driverID)) {
		return
	}
	message, err := driverMessage(ctx, s.db, driverID)
	if err != nil {
		slog.Error("driver not notified", "error", err)
		return
	}
	s.hub.publish(driverTopic(driverID), message)
}

// publishSession tells the driver and the operators about a changed session.
// Call it after commit, so that nobody sees a change that was rolled back.
func (s *Server) publishSession(ctx context.Context, changed *session) {
	if changed.DriverID != nil {
		s.publishToDriver(ctx, *changed.DriverID)
	}
	topic := operatorsTopic(changed.ParkingID)
	if !s.hub.hasSubscribers(topic) {
		return
	}
	message, err := unfinishedSessions(context.WithoutCancel(ctx), s.db, changed.ParkingID)
	if err != nil {
		slog.Error("operators not notified", "error", err)
		return
	}
	s.hub.publish(topic, message)
	// A session becomes Paid once, and that is when the barrier opens.
	if changed.State == statePaid {
		s.hub.publish(topic, barrierMessage{"barrier", changed.ID, changed.Plate, "open"})
	}
}
