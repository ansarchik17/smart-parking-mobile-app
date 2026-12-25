package api

import (
	"context"
	"net/http"
	"net/url"
	"slices"
	"strconv"
	"strings"
	"time"
	"unicode/utf8"

	"github.com/jackc/pgx/v5"

	"github.com/ansarchik17/smart-parking-mobile-app/backend/internal/rules"
)

const (
	correctionLifetime = 15 * time.Minute
	maxReason          = 300
)

func validReason(reason string) bool {
	reason = strings.TrimSpace(reason)
	return reason != "" && utf8.RuneCountInString(reason) <= maxReason
}

// auditEntry is written in the same transaction as the change itself.
type auditEntry struct {
	action, target string
	before, after  map[string]any
	reason         *string
}

func audit(
	ctx context.Context, tx pgx.Tx, op *operator, p *parking, at time.Time, e auditEntry,
) error {
	var before, after any // A nil map would be saved as JSON null.
	if e.before != nil {
		before = e.before
	}
	if e.after != nil {
		after = e.after
	}
	_, err := tx.Exec(ctx, `
		INSERT INTO audit_log
			(user_id, parking_id, action, target, before, after, reason, created_at)
		VALUES ($1, $2, $3, $4, $5, $6, $7, $8)`,
		op.ID, p.ID, e.action, e.target, before, after, e.reason, at)
	return err
}

// changeSpaces runs an operator's change in a transaction and shows the result to drivers.
func (s *Server) changeSpaces(
	ctx context.Context, change func(tx pgx.Tx, at time.Time) (*parking, error),
) error {
	var states *statesOut
	err := s.tx(ctx, func(tx pgx.Tx) error {
		at := now()
		p, err := change(tx, at)
		if err != nil {
			return err
		}
		if states, err = computeStates(ctx, tx, p, at); err != nil {
			return err
		}
		_, err = saveChanges(ctx, tx, states)
		return err
	})
	if err == nil {
		s.publishStates(states)
	}
	return err
}

// listFor answers with rows of the parking from the path, if the operator may see it.
func listFor[T any](
	s *Server, w http.ResponseWriter, r *http.Request, op *operator, query string, args ...any,
) error {
	id, err := pathID(r)
	if err != nil {
		return err
	}
	if err := requireAccess(r.Context(), s.db, op, id); err != nil {
		return err
	}
	rows, err := s.db.Query(r.Context(), query, append([]any{id}, args...)...)
	if err != nil {
		return err
	}
	out, err := pgx.CollectRows(rows, pgx.RowToStructByPos[T])
	if err != nil {
		return err
	}
	return reply(w, http.StatusOK, out)
}

// Closures

type closureOut struct {
	ID       int       `json:"id"`
	SpaceID  int       `json:"space_id"`
	Reason   string    `json:"reason"`
	OpenedAt time.Time `json:"opened_at"`
}

func (s *Server) getClosures(w http.ResponseWriter, r *http.Request, op *operator) error {
	return listFor[closureOut](s, w, r, op, `
		SELECT c.id, c.space_id, c.reason, c.opened_at
		FROM closure c JOIN space s ON s.id = c.space_id
		WHERE s.parking_id = $1 AND c.closed_at IS NULL ORDER BY c.space_id`)
}

type closureIn struct {
	ParkingID int `json:"parking_id"`
	// Without SpaceIDs the whole parking is closed.
	SpaceIDs []int  `json:"space_ids"`
	Reason   string `json:"reason"`
}

func (b closureIn) valid() bool {
	return b.ParkingID != 0 && (b.SpaceIDs == nil || len(b.SpaceIDs) > 0) && validReason(b.Reason)
}

type closable struct {
	ID     int
	Label  string
	Closed bool
}

// closeSpaces closes the given spaces or the whole parking (FR-33). Spaces
// that are already closed are skipped.
func (s *Server) closeSpaces(w http.ResponseWriter, r *http.Request, op *operator) error {
	body, err := read[closureIn](w, r)
	if err != nil {
		return err
	}
	ctx, reason := r.Context(), strings.TrimSpace(body.Reason)
	out := []closureOut{}
	err = s.changeSpaces(ctx, func(tx pgx.Tx, at time.Time) (*parking, error) {
		p, err := lockWithAccess(ctx, tx, op, body.ParkingID)
		if err != nil {
			return nil, err
		}
		rows, err := tx.Query(ctx, `
			SELECT s.id, s.label, c.id IS NOT NULL
			FROM space s LEFT JOIN closure c ON c.space_id = s.id AND c.closed_at IS NULL
			WHERE s.parking_id = $1 AND ($2::int[] IS NULL OR s.id = ANY($2))
			ORDER BY s.id`, p.ID, body.SpaceIDs)
		if err != nil {
			return nil, err
		}
		spaces, err := pgx.CollectRows(rows, pgx.RowToStructByPos[closable])
		if err != nil {
			return nil, err
		}
		for _, id := range body.SpaceIDs {
			if !slices.ContainsFunc(spaces, func(c closable) bool { return c.ID == id }) {
				return nil, fail(http.StatusNotFound, "Место не найдено.")
			}
		}
		for _, space := range spaces {
			if space.Closed {
				continue
			}
			closure := closureOut{SpaceID: space.ID, Reason: reason, OpenedAt: at}
			if err := tx.QueryRow(ctx, `
				INSERT INTO closure (space_id, reason, opened_by, opened_at)
				VALUES ($1, $2, $3, $4) RETURNING id`,
				space.ID, reason, op.ID, at).Scan(&closure.ID); err != nil {
				return nil, err
			}
			if err := audit(ctx, tx, op, p, at, auditEntry{
				action: "close_space", target: "space " + space.Label, reason: &reason,
			}); err != nil {
				return nil, err
			}
			out = append(out, closure)
		}
		if len(out) == 0 {
			return nil, fail(http.StatusConflict, "Эти места уже закрыты.")
		}
		return p, nil
	})
	if err != nil {
		return err
	}
	return reply(w, http.StatusCreated, out)
}

func (s *Server) removeClosure(w http.ResponseWriter, r *http.Request, op *operator) error {
	id, err := pathID(r)
	if err != nil {
		return err
	}
	ctx := r.Context()
	err = s.changeSpaces(ctx, func(tx pgx.Tx, at time.Time) (*parking, error) {
		p, err := lockByRow(ctx, tx, op, `
			SELECT s.parking_id FROM closure c JOIN space s ON s.id = c.space_id
			WHERE c.id = $1`, id)
		if err != nil {
			return nil, err
		}
		var label, reason string
		found, err := orNil(&label, tx.QueryRow(ctx, `
			UPDATE closure c SET closed_at = $2, closed_by = $3 FROM space s
			WHERE c.id = $1 AND s.id = c.space_id AND c.closed_at IS NULL
			RETURNING s.label, c.reason`, id, at, op.ID).Scan(&label, &reason))
		if err != nil {
			return nil, err
		}
		if found == nil {
			return nil, fail(http.StatusConflict, "Место уже открыто.")
		}
		return p, audit(ctx, tx, op, p, at, auditEntry{
			action: "open_space", target: "space " + label,
			before: map[string]any{"closure_reason": reason},
		})
	})
	if err != nil {
		return err
	}
	return noContent(w)
}

// Corrections

type correctionOut struct {
	ID        int          `json:"id"`
	SpaceID   int          `json:"space_id"`
	Detected  rules.Status `json:"detected_state"`
	Corrected rules.Status `json:"corrected_state"`
	Reason    string       `json:"reason"`
	CreatedAt time.Time    `json:"created_at"`
	ExpiresAt time.Time    `json:"expires_at"`
}

// getCorrections lists corrections that are in force now.
func (s *Server) getCorrections(w http.ResponseWriter, r *http.Request, op *operator) error {
	return listFor[correctionOut](s, w, r, op, `
		SELECT c.id, c.space_id, c.detected_state, c.corrected_state, c.reason,
		       c.created_at, c.expires_at
		FROM correction c JOIN space s ON s.id = c.space_id
		WHERE s.parking_id = $1 AND c.removed_at IS NULL AND c.expires_at > $2
		ORDER BY c.space_id`, now())
}

type correctionIn struct {
	SpaceID int          `json:"space_id"`
	State   rules.Status `json:"state"`
	Reason  string       `json:"reason"`
}

func (b correctionIn) valid() bool {
	return (b.State == rules.Free || b.State == rules.Occupied) && validReason(b.Reason)
}

// correctState overrides the camera for 15 minutes (FR-35). A new correction
// replaces the previous one.
func (s *Server) correctState(w http.ResponseWriter, r *http.Request, op *operator) error {
	body, err := read[correctionIn](w, r)
	if err != nil {
		return err
	}
	ctx := r.Context()
	out := correctionOut{
		SpaceID: body.SpaceID, Corrected: body.State, Reason: strings.TrimSpace(body.Reason),
	}
	err = s.changeSpaces(ctx, func(tx pgx.Tx, at time.Time) (*parking, error) {
		p, err := lockByRow(ctx, tx, op, `SELECT parking_id FROM space WHERE id = $1`, body.SpaceID)
		if err != nil {
			return nil, err
		}
		var label string
		var known rules.Known
		if err := tx.QueryRow(ctx, `
			SELECT s.label, st.detected, st.observed_at
			FROM space s LEFT JOIN space_state st ON st.space_id = s.id WHERE s.id = $1`,
			body.SpaceID).Scan(&label, &known.Detected, &known.ObservedAt); err != nil {
			return nil, err
		}
		out.Detected = rules.Display(known, at, p.limit()).Status
		out.CreatedAt, out.ExpiresAt = at, at.Add(correctionLifetime)
		if _, err := tx.Exec(ctx,
			`UPDATE correction SET removed_at = $2 WHERE space_id = $1 AND removed_at IS NULL`,
			body.SpaceID, at); err != nil {
			return nil, err
		}
		if err := tx.QueryRow(ctx, `
			INSERT INTO correction (space_id, detected_state, corrected_state, reason,
			                        created_by, created_at, expires_at)
			VALUES ($1, $2, $3, $4, $5, $6, $7) RETURNING id`,
			out.SpaceID, string(out.Detected), string(out.Corrected), out.Reason,
			op.ID, out.CreatedAt, out.ExpiresAt).Scan(&out.ID); err != nil {
			return nil, err
		}
		return p, audit(ctx, tx, op, p, at, auditEntry{
			action: "correct_state", target: "space " + label,
			before: map[string]any{"detected": out.Detected},
			after:  map[string]any{"corrected": out.Corrected},
			reason: &out.Reason,
		})
	})
	if err != nil {
		return err
	}
	return reply(w, http.StatusCreated, out)
}

func (s *Server) removeCorrection(w http.ResponseWriter, r *http.Request, op *operator) error {
	id, err := pathID(r)
	if err != nil {
		return err
	}
	ctx := r.Context()
	err = s.changeSpaces(ctx, func(tx pgx.Tx, at time.Time) (*parking, error) {
		p, err := lockByRow(ctx, tx, op, `
			SELECT s.parking_id FROM correction c JOIN space s ON s.id = c.space_id
			WHERE c.id = $1`, id)
		if err != nil {
			return nil, err
		}
		var label, corrected string
		found, err := orNil(&label, tx.QueryRow(ctx, `
			UPDATE correction c SET removed_at = $2 FROM space s
			WHERE c.id = $1 AND s.id = c.space_id
			  AND c.removed_at IS NULL AND c.expires_at > $2
			RETURNING s.label, c.corrected_state`, id, at).Scan(&label, &corrected))
		if err != nil {
			return nil, err
		}
		if found == nil {
			return nil, fail(http.StatusConflict, "Исправление уже не действует.")
		}
		return p, audit(ctx, tx, op, p, at, auditEntry{
			action: "remove_correction", target: "space " + label,
			before: map[string]any{"corrected": corrected},
		})
	})
	if err != nil {
		return err
	}
	return noContent(w)
}

// Sessions

var allStates = []string{
	stateOpen, stateAwaitingPayment, statePaid, statePaymentFailed, stateNeedsReview, stateClosed,
}

// getSessions lists unfinished sessions, newest first. `state` picks other
// states, the last 200 sessions at most; `problems` leaves only those that
// need the operator (FR-36).
func (s *Server) getSessions(w http.ResponseWriter, r *http.Request, op *operator) error {
	id, err := pathID(r)
	if err != nil {
		return err
	}
	ctx, query := r.Context(), r.URL.Query()
	if err := requireAccess(ctx, s.db, op, id); err != nil {
		return err
	}
	var out []operatorSessionOut
	if states := query["state"]; len(states) > 0 {
		for _, state := range states {
			if !slices.Contains(allStates, state) {
				return errBadRequest
			}
		}
		list, err := listSessions(ctx, s.db, `
			WHERE ps.parking_id = $1 AND ps.state = ANY($2)
			ORDER BY ps.id DESC LIMIT 200`, id, states)
		if err != nil {
			return err
		}
		out = []operatorSessionOut{}
		for _, item := range list {
			out = append(out, item.operatorOut(now()))
		}
	} else {
		message, err := unfinishedSessions(ctx, s.db, id)
		if err != nil {
			return err
		}
		out = message.Sessions
	}
	if query.Has("problems") {
		only, err := strconv.ParseBool(query.Get("problems"))
		if err != nil {
			return errBadRequest
		}
		if only {
			out = slices.DeleteFunc(out, func(s operatorSessionOut) bool { return s.Problem == nil })
		}
	}
	return reply(w, http.StatusOK, out)
}

type resolveIn struct {
	Action string  `json:"action"`
	Plate  *string `json:"plate"`
	Reason string  `json:"reason"`
}

func (b resolveIn) valid() bool {
	known := b.Action == "enter_plate" || b.Action == "allow_exit" || b.Action == "close"
	return known && (b.Action == "enter_plate") == (b.Plate != nil) && validReason(b.Reason)
}

func snapshot(s *session) map[string]any {
	return map[string]any{"state": s.State, "plate": s.Plate, "amount": s.Amount}
}

// resolveSession answers with the session that changed (FR-37). If the plate
// was read only by the operator at the exit, this is the open session of that car.
func (s *Server) resolveSession(w http.ResponseWriter, r *http.Request, op *operator) error {
	id, err := pathID(r)
	if err != nil {
		return err
	}
	body, err := read[resolveIn](w, r)
	if err != nil {
		return err
	}
	ctx, reason := r.Context(), strings.TrimSpace(body.Reason)
	var changed []*session
	err = s.tx(ctx, func(tx pgx.Tx) error {
		p, err := lockByRow(ctx, tx, op,
			`SELECT parking_id FROM parking_session WHERE id = $1`, id)
		if err != nil {
			return err
		}
		current, err := findSession(ctx, tx, `WHERE ps.id = $1`+lockSession, id)
		if err != nil {
			return err
		}
		at, before := now(), snapshot(current)
		changed = []*session{current}
		if body.Action == "enter_plate" {
			changed, err = enterPlate(ctx, tx, current, *body.Plate, at)
		} else {
			err = settle(ctx, tx, current, body.Action, at, op)
		}
		if err != nil {
			return err
		}
		after := snapshot(changed[0])
		after["session_id"] = changed[0].ID
		return audit(ctx, tx, op, p, at, auditEntry{
			action: body.Action, target: "session " + strconv.Itoa(id),
			before: before, after: after, reason: &reason,
		})
	})
	if err != nil {
		return err
	}
	for _, item := range changed {
		s.publishSession(ctx, item)
	}
	return reply(w, http.StatusOK, changed[0].operatorOut(now()))
}

// settle lets the car out without payment or closes the session.
func settle(
	ctx context.Context, tx pgx.Tx, s *session, action string, at time.Time, op *operator,
) error {
	if !s.active() && s.State != stateNeedsReview {
		return fail(http.StatusConflict, "Эта стоянка уже завершена.")
	}
	if action == "allow_exit" && s.State == stateOpen {
		return fail(http.StatusConflict, "Машина ещё не у выезда. Стоянку можно закрыть.")
	}
	if err := cancelPayment(ctx, tx, s.ID, at); err != nil {
		return err
	}
	if action == "allow_exit" {
		return allowExit(ctx, tx, s, barrierOperator, at, &op.ID)
	}
	s.State, s.ClosedAt = stateClosed, &at
	return updateSession(ctx, tx, s)
}

func enterPlate(
	ctx context.Context, tx pgx.Tx, s *session, text string, at time.Time,
) ([]*session, error) {
	if s.State != stateNeedsReview {
		return nil, fail(http.StatusConflict, "Номер можно ввести только для спорной стоянки.")
	}
	plate, ok := rules.NormalizePlate(text)
	if !ok {
		return nil, errPlate
	}
	active, err := lockActiveByPlate(ctx, tx, plate)
	if err != nil {
		return nil, err
	}
	if s.ExitAt == nil { // Not read at the entry: the session continues.
		if active != nil {
			return nil, fail(http.StatusConflict, "У этой машины уже есть открытая стоянка.")
		}
		if s.DriverID, err = driverOfPlate(ctx, tx, plate); err != nil {
			return nil, err
		}
		s.Plate, s.State = &plate, stateOpen
		return []*session{s}, updateSession(ctx, tx, s)
	}
	// Not read at the exit: finish the session that was opened at the entry.
	if active == nil || active.State != stateOpen || active.EntryAt.After(*s.ExitAt) {
		return nil, fail(http.StatusConflict, "Открытой стоянки с таким номером нет.")
	}
	if err := recordExit(ctx, tx, active, *s.ExitAt); err != nil {
		return nil, err
	}
	s.Plate, s.State, s.ClosedAt = &plate, stateClosed, &at
	return []*session{active, s}, updateSession(ctx, tx, s)
}

type barrierEventOut struct {
	SessionID int       `json:"session_id"`
	Plate     *string   `json:"plate"`
	Reason    string    `json:"reason"`
	CreatedAt time.Time `json:"created_at"`
}

// getBarrierEvents lists the last 20 times the simulated barrier opened (FR-30).
func (s *Server) getBarrierEvents(w http.ResponseWriter, r *http.Request, op *operator) error {
	return listFor[barrierEventOut](s, w, r, op, `
		SELECT b.session_id, ps.plate, b.reason, b.created_at
		FROM barrier_event b JOIN parking_session ps ON ps.id = b.session_id
		WHERE ps.parking_id = $1 ORDER BY b.id DESC LIMIT 20`)
}

// Tariff, log and report

type tariffIn struct {
	PricePerHour *int   `json:"price_per_hour"`
	GraceMinutes *int   `json:"grace_minutes"`
	Reason       string `json:"reason"`
}

func (b tariffIn) valid() bool {
	return b.PricePerHour != nil && *b.PricePerHour >= 0 && *b.PricePerHour <= 100_000 &&
		b.GraceMinutes != nil && *b.GraceMinutes >= 0 && *b.GraceMinutes <= 59 &&
		validReason(b.Reason)
}

// setTariff applies only to sessions opened after the change (FR-40).
func (s *Server) setTariff(w http.ResponseWriter, r *http.Request, op *operator) error {
	id, err := pathID(r)
	if err != nil {
		return err
	}
	body, err := read[tariffIn](w, r)
	if err != nil {
		return err
	}
	ctx, reason := r.Context(), strings.TrimSpace(body.Reason)
	next := tariff{PricePerHour: *body.PricePerHour, GraceMinutes: *body.GraceMinutes}
	err = s.tx(ctx, func(tx pgx.Tx) error {
		p, err := lockWithAccess(ctx, tx, op, id)
		if err != nil {
			return err
		}
		at := now()
		old, err := currentTariff(ctx, tx, p.ID, at)
		if err != nil {
			return err
		}
		if _, err := tx.Exec(ctx, `
			INSERT INTO tariff (parking_id, price_per_hour, rounding_grace_min, valid_from)
			VALUES ($1, $2, $3, $4)`, p.ID, next.PricePerHour, next.GraceMinutes, at); err != nil {
			return err
		}
		fields := func(t tariff) map[string]any {
			return map[string]any{"price_per_hour": t.PricePerHour, "grace_minutes": t.GraceMinutes}
		}
		return audit(ctx, tx, op, p, at, auditEntry{
			action: "set_tariff", target: "parking " + strconv.Itoa(p.ID),
			before: fields(old), after: fields(next), reason: &reason,
		})
	})
	if err != nil {
		return err
	}
	return reply(w, http.StatusOK, next.out())
}

// queryInt reads a number from the address. Without it returns the default.
func queryInt(query url.Values, name string, byDefault int) (int, error) {
	if !query.Has(name) {
		return byDefault, nil
	}
	n, err := strconv.ParseInt(query.Get(name), 10, 32)
	if err != nil {
		return 0, errBadRequest
	}
	return int(n), nil
}

type auditOut struct {
	ID        int64          `json:"id"`
	Login     string         `json:"login"`
	Action    string         `json:"action"`
	Target    string         `json:"target"`
	Before    map[string]any `json:"before"`
	After     map[string]any `json:"after"`
	Reason    *string        `json:"reason"`
	CreatedAt time.Time      `json:"created_at"`
}

// getAudit answers newest first. For the next page pass the last id as `before_id`.
func (s *Server) getAudit(w http.ResponseWriter, r *http.Request, op *operator) error {
	query := r.URL.Query()
	parkingID, err := queryInt(query, "parking_id", 0)
	if err != nil {
		return err
	}
	beforeID, err := queryInt(query, "before_id", 0)
	if err != nil {
		return err
	}
	limit, err := queryInt(query, "limit", 50)
	if err != nil {
		return err
	}
	if limit < 1 || limit > 200 {
		return errBadRequest
	}
	if err := requireAccess(r.Context(), s.db, op, parkingID); err != nil {
		return err
	}
	rows, err := s.db.Query(r.Context(), `
		SELECT a.id, u.login, a.action, a.target, a.before, a.after, a.reason, a.created_at
		FROM audit_log a JOIN user_account u ON u.id = a.user_id
		WHERE a.parking_id = $1 AND ($2 = 0 OR a.id < $2)
		ORDER BY a.id DESC LIMIT $3`, parkingID, beforeID, limit)
	if err != nil {
		return err
	}
	out, err := pgx.CollectRows(rows, pgx.RowToStructByPos[auditOut])
	if err != nil {
		return err
	}
	return reply(w, http.StatusOK, out)
}

type qualityReport struct {
	From time.Time `json:"from"`
	To   time.Time `json:"to"`
	// Share of time from 0 to 1 over all spaces, nil if there is no data.
	UnknownShare    *float64 `json:"unknown_share"`
	Corrections     int      `json:"corrections"`
	GateReads       int      `json:"gate_reads"`
	FailedGateReads int      `json:"failed_gate_reads"`
}

// getQualityReport describes the data quality of a period (FR-39). Time in the
// future is not counted.
func (s *Server) getQualityReport(w http.ResponseWriter, r *http.Request, op *operator) error {
	query := r.URL.Query()
	parkingID, err := queryInt(query, "parking_id", 0)
	if err != nil {
		return err
	}
	from, fromErr := time.Parse(time.RFC3339, query.Get("from"))
	to, toErr := time.Parse(time.RFC3339, query.Get("to"))
	if fromErr != nil || toErr != nil {
		return errBadRequest
	}
	if err := requireAccess(r.Context(), s.db, op, parkingID); err != nil {
		return err
	}
	if !from.Before(to) {
		return fail(http.StatusUnprocessableEntity, "Начало периода должно быть раньше конца.")
	}
	finish := to
	if now := now(); now.Before(finish) {
		finish = now
	}
	out := qualityReport{From: from, To: to}
	err = s.db.QueryRow(r.Context(), `
		WITH period AS (
			SELECT h.state,
			       greatest(h.started_at, $2) AS begins,
			       least(coalesce(
			           lead(h.started_at) OVER (PARTITION BY h.space_id ORDER BY h.id), $3
			       ), $3) AS ends
			FROM state_history h JOIN space s ON s.id = h.space_id
			WHERE s.parking_id = $1 AND h.started_at < $3
		), share AS (
			SELECT coalesce(sum(extract(epoch FROM ends - begins)) FILTER (WHERE state = 'unknown'), 0)
			       / nullif(sum(extract(epoch FROM ends - begins)), 0) AS value
			FROM period WHERE ends > begins
		)
		SELECT (SELECT round(value, 4)::float8 FROM share),
		       (SELECT count(*) FROM correction c JOIN space s ON s.id = c.space_id
		        WHERE s.parking_id = $1 AND c.created_at >= $2 AND c.created_at < $4),
		       count(g.id), count(g.id) FILTER (WHERE NOT g.recognized)
		FROM gate_event g JOIN device d ON d.id = g.device_id
		WHERE d.parking_id = $1 AND g.occurred_at >= $2 AND g.occurred_at < $4`,
		parkingID, from, finish, to,
	).Scan(&out.UnknownShare, &out.Corrections, &out.GateReads, &out.FailedGateReads)
	if err != nil {
		return err
	}
	return reply(w, http.StatusOK, out)
}

// liveOperator sends unfinished sessions and barrier openings. It closes with
// 4401 when the operator's session ends.
func (s *Server) liveOperator(w http.ResponseWriter, r *http.Request) error {
	id, err := pathID(r)
	if err != nil {
		return err
	}
	conn, err := accept(w, r)
	if err != nil {
		return nil // Accept has answered already.
	}
	defer conn.CloseNow()
	ctx := r.Context()
	token := receiveToken(ctx, conn)
	op, err := findOperator(ctx, s.db, token)
	if err != nil {
		return closeFailed(conn, r, err)
	}
	if op == nil {
		_ = conn.Close(closeUnauthorized, "")
		return nil
	}
	ok, err := hasAccess(ctx, s.db, op, id)
	if err != nil {
		return closeFailed(conn, r, err)
	}
	if !ok {
		_ = conn.Close(closeForbidden, "")
		return nil
	}
	// Subscribe before reading, so that no change is lost in between.
	sub := s.hub.subscribe(operatorsTopic(id))
	defer s.hub.unsubscribe(operatorsTopic(id), sub)
	message, err := unfinishedSessions(ctx, s.db, id)
	if err != nil {
		return closeFailed(conn, r, err)
	}
	ctx, cancel := context.WithCancel(ctx)
	defer cancel()
	go s.closeWhenExpired(ctx, token, sub)
	stream(ctx, conn, sub, message)
	return nil
}

func (s *Server) closeWhenExpired(ctx context.Context, token string, sub *subscriber) {
	ticker := time.NewTicker(s.cfg.LiveCheck)
	defer ticker.Stop()
	for {
		select {
		case <-ctx.Done():
			return
		case <-ticker.C:
			if op, err := findOperator(ctx, s.db, token); err == nil && op == nil {
				sub.close(closeUnauthorized)
				return
			}
		}
	}
}
