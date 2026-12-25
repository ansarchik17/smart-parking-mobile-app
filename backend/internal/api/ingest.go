package api

import (
	"context"
	"net/http"
	"slices"
	"time"

	"github.com/jackc/pgx/v5"

	"github.com/ansarchik17/smart-parking-mobile-app/backend/internal/rules"
	"github.com/ansarchik17/smart-parking-mobile-app/backend/internal/store"
)

const (
	maxClockAhead = 2 * time.Second
	maxBatch      = 1000
)

type observationIn struct {
	SpaceID    int          `json:"space_id"`
	ObservedAt time.Time    `json:"observed_at"`
	State      rules.Status `json:"state"`
	Confidence *float64     `json:"confidence"`
	Reason     *string      `json:"reason"`
}

type gateEventIn struct {
	Direction  string    `json:"direction"`
	PlateText  *string   `json:"plate_text"`
	Confidence *float64  `json:"confidence"`
	Recognized *bool     `json:"recognized"`
	OccurredAt time.Time `json:"occurred_at"`
}

type ingestIn struct {
	DeviceID     string          `json:"device_id"`
	Observations []observationIn `json:"observations"`
	GateEvents   []gateEventIn   `json:"gate_events"`
}

func validConfidence(c *float64) bool { return c == nil || *c >= 0 && *c <= 1 }

func (b ingestIn) valid() bool {
	for _, o := range b.Observations {
		if o.State != rules.Free && o.State != rules.Occupied && o.State != rules.Unknown ||
			o.Reason != nil && *o.Reason != "low_confidence" && *o.Reason != "view_lost" ||
			o.ObservedAt.IsZero() || !validConfidence(o.Confidence) {
			return false
		}
	}
	for _, e := range b.GateEvents {
		if e.Direction != "in" && e.Direction != "out" ||
			e.PlateText != nil && len(*e.PlateText) > 40 ||
			e.Recognized == nil || e.OccurredAt.IsZero() || !validConfidence(e.Confidence) {
			return false
		}
	}
	return len(b.Observations) <= maxBatch && len(b.GateEvents) <= maxBatch
}

// ingestOut: rejected items must not be sent again, they would be rejected every time.
type ingestOut struct {
	Accepted int `json:"accepted"`
	Rejected int `json:"rejected"`
}

type device struct {
	ID        string
	ParkingID int
}

func (s *Server) forDevice(
	next func(w http.ResponseWriter, r *http.Request, d device) error,
) http.Handler {
	return handler(func(w http.ResponseWriter, r *http.Request) error {
		var d device
		found, err := orNil(&d, s.db.QueryRow(r.Context(),
			`SELECT id, parking_id FROM device WHERE token_hash = $1`, store.HashToken(bearer(r)),
		).Scan(&d.ID, &d.ParkingID))
		if err != nil {
			return err
		}
		if found == nil {
			return fail(http.StatusUnauthorized, "Unknown device token")
		}
		return next(w, r, d)
	})
}

// ingest takes data from the edge device (architecture, sections 6.4 and 13.1).
func (s *Server) ingest(w http.ResponseWriter, r *http.Request, d device) error {
	body, err := read[ingestIn](w, r)
	if err != nil {
		return err
	}
	if body.DeviceID != d.ID {
		return fail(http.StatusForbidden, "The token belongs to another device")
	}
	ctx := r.Context()
	var states *statesOut
	var out ingestOut
	var observed bool
	changed := map[int]*session{}
	err = s.tx(ctx, func(tx pgx.Tx) error {
		p, err := lockParking(ctx, tx, d.ParkingID)
		if err != nil {
			return err
		}
		now := now()
		latest := now.Add(maxClockAhead)
		clockError := false

		observations, err := newestObservations(ctx, tx, p, body.Observations, latest)
		if err != nil {
			return err
		}
		out.Accepted, clockError = observations.accepted, observations.clockError
		observed = observations.accepted > 0
		if err := saveObservations(ctx, tx, observations.newest); err != nil {
			return err
		}

		events := slices.Clone(body.GateEvents)
		slices.SortStableFunc(events, func(a, b gateEventIn) int {
			return a.OccurredAt.Compare(b.OccurredAt)
		})
		for _, e := range events {
			if e.OccurredAt.After(latest) {
				clockError = true
				continue
			}
			out.Accepted++
			session, err := applyGateEvent(ctx, tx, p, d, e)
			if err != nil {
				return err
			}
			if session != nil {
				changed[session.ID] = session
			}
		}

		if _, err := tx.Exec(ctx,
			`UPDATE device SET last_seen_at = $2, clock_error = $3 WHERE id = $1`,
			d.ID, now, clockError); err != nil {
			return err
		}
		if states, err = computeStates(ctx, tx, p, now); err != nil {
			return err
		}
		_, err = saveChanges(ctx, tx, states)
		return err
	})
	if err != nil {
		return err
	}
	// Sent even if no state changed: phones need the new time of the data.
	if observed {
		s.publishStates(states)
	}
	for _, session := range changed {
		s.publishSession(ctx, session)
	}
	out.Rejected = len(body.Observations) + len(body.GateEvents) - out.Accepted
	return reply(w, http.StatusOK, out)
}

type acceptedObservations struct {
	newest     map[int]observationIn
	accepted   int
	clockError bool
}

// newestObservations skips data from the future and from unknown spaces and
// leaves one observation per space.
func newestObservations(
	ctx context.Context, tx pgx.Tx, p *parking, all []observationIn, latest time.Time,
) (acceptedObservations, error) {
	result := acceptedObservations{newest: map[int]observationIn{}}
	rows, err := tx.Query(ctx, `SELECT id FROM space WHERE parking_id = $1`, p.ID)
	if err != nil {
		return result, err
	}
	ids, err := pgx.CollectRows(rows, pgx.RowTo[int])
	if err != nil {
		return result, err
	}
	for _, o := range all {
		if o.ObservedAt.After(latest) {
			result.clockError = true
			continue
		}
		if !slices.Contains(ids, o.SpaceID) {
			continue
		}
		result.accepted++
		if known, ok := result.newest[o.SpaceID]; !ok || o.ObservedAt.After(known.ObservedAt) {
			result.newest[o.SpaceID] = o
		}
	}
	return result, nil
}

func saveObservations(ctx context.Context, tx pgx.Tx, newest map[int]observationIn) error {
	batch := &pgx.Batch{}
	for _, o := range newest {
		// Data buffered during an outage can arrive after newer data.
		batch.Queue(`
			INSERT INTO space_state AS old
				(space_id, detected, detected_reason, confidence, observed_at, shown, source)
			VALUES ($1, $2, $3, $4, $5, 'unknown', 'system')
			ON CONFLICT (space_id) DO UPDATE
			SET detected = excluded.detected, detected_reason = excluded.detected_reason,
			    confidence = excluded.confidence, observed_at = excluded.observed_at
			WHERE old.observed_at IS NULL OR old.observed_at < excluded.observed_at`,
			o.SpaceID, string(o.State), o.Reason, o.Confidence, o.ObservedAt)
	}
	return tx.SendBatch(ctx, batch).Close()
}

// applyGateEvent returns the changed session, if any.
func applyGateEvent(
	ctx context.Context, tx pgx.Tx, p *parking, d device, e gateEventIn,
) (*session, error) {
	// A plate in a wrong format is a failed read, too.
	var plate *string
	text := e.PlateText
	if *e.Recognized && text != nil {
		if normal, ok := rules.NormalizePlate(*text); ok {
			plate, text = &normal, &normal
		}
	}
	tag, err := tx.Exec(ctx, `
		INSERT INTO gate_event
			(device_id, direction, plate_text, confidence, recognized, occurred_at)
		VALUES ($1, $2, $3, $4, $5, $6) ON CONFLICT DO NOTHING`,
		d.ID, e.Direction, text, e.Confidence, plate != nil, e.OccurredAt)
	if err != nil || tag.RowsAffected() == 0 {
		return nil, err // Without an error the event was sent twice.
	}
	if e.Direction == "in" {
		return vehicleEntered(ctx, tx, p, plate, e.OccurredAt)
	}
	return vehicleAtExit(ctx, tx, p, plate, e.OccurredAt)
}
