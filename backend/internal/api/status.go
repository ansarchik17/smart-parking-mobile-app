package api

import (
	"context"
	"net/http"
	"time"

	"github.com/jackc/pgx/v5"

	"github.com/ansarchik17/smart-parking-mobile-app/backend/internal/rules"
)

type parking struct {
	ID              int
	Name            string
	Lat, Lon        float64
	EntryMode       string
	FreshnessLimitS int
}

func (p *parking) limit() time.Duration { return time.Duration(p.FreshnessLimitS) * time.Second }

type tariffOut struct {
	PricePerHour int `json:"price_per_hour"`
	GraceMinutes int `json:"grace_minutes"`
}

type parkingOut struct {
	ID              int       `json:"id"`
	Name            string    `json:"name"`
	Lat             float64   `json:"lat"`
	Lon             float64   `json:"lon"`
	EntryMode       string    `json:"entry_mode"`
	FreshnessLimitS int       `json:"freshness_limit_s"`
	Tariff          tariffOut `json:"tariff"`
	summary
}

// summary has no numbers when the data is stale, so old ones cannot be shown (FR-03).
type summary struct {
	Free      *int       `json:"free"`
	Occupied  *int       `json:"occupied"`
	UpdatedAt *time.Time `json:"updated_at"`
}

type spaceOut struct {
	ID       int     `json:"id"`
	Label    string  `json:"label"`
	X        float64 `json:"x"`
	Y        float64 `json:"y"`
	Distance int     `json:"distance_from_entrance_m"`
}

type spaceState struct {
	SpaceID   int          `json:"space_id"`
	State     rules.Status `json:"state"`
	Source    rules.Source `json:"source"`
	Reason    *string      `json:"reason"`
	StateTime *time.Time   `json:"state_time"`
}

// statesOut is everything the schematic needs. The live channel sends the same.
type statesOut struct {
	Type       string    `json:"type"`
	ParkingID  int       `json:"parking_id"`
	ServerTime time.Time `json:"server_time"`
	summary
	Spaces []spaceState `json:"spaces"`
}

const selectParking = `
	SELECT id, name, lat, lon, entry_mode, freshness_limit_s FROM parking`

func findParking(ctx context.Context, q querier, id int) (*parking, error) {
	rows, err := q.Query(ctx, selectParking+` WHERE id = $1`, id)
	if err != nil {
		return nil, err
	}
	return orNil(pgx.CollectExactlyOneRow(rows, pgx.RowToAddrOfStructByPos[parking]))
}

// lockParking makes changes of one parking run one after another.
func lockParking(ctx context.Context, tx pgx.Tx, id int) (*parking, error) {
	rows, err := tx.Query(ctx, selectParking+` WHERE id = $1 FOR NO KEY UPDATE`, id)
	if err != nil {
		return nil, err
	}
	return orNil(pgx.CollectExactlyOneRow(rows, pgx.RowToAddrOfStructByPos[parking]))
}

func computeStates(ctx context.Context, q querier, p *parking, now time.Time) (*statesOut, error) {
	rows, err := q.Query(ctx, `
		SELECT s.id, st.detected, st.detected_reason, st.observed_at,
		       cl.reason, cl.opened_at, co.corrected_state, co.created_at
		FROM space s
		LEFT JOIN space_state st ON st.space_id = s.id
		LEFT JOIN closure cl ON cl.space_id = s.id AND cl.closed_at IS NULL
		LEFT JOIN LATERAL (
			SELECT corrected_state, created_at FROM correction
			WHERE space_id = s.id AND removed_at IS NULL AND expires_at > $2
			ORDER BY id DESC LIMIT 1
		) co ON true
		WHERE s.parking_id = $1
		ORDER BY s.id`, p.ID, now)
	if err != nil {
		return nil, err
	}
	out := &statesOut{Type: "states", ParkingID: p.ID, ServerTime: now, Spaces: []spaceState{}}
	var id int
	var known rules.Known
	var closedAt, correctedAt *time.Time
	free, occupied := 0, 0
	_, err = pgx.ForEachRow(rows, []any{
		&id, &known.Detected, &known.DetectedReason, &known.ObservedAt,
		&known.ClosureReason, &closedAt, &known.Corrected, &correctedAt,
	}, func() error {
		shown := rules.Display(known, now, p.limit())
		at := known.ObservedAt
		if closedAt != nil {
			at = closedAt
		} else if correctedAt != nil {
			at = correctedAt
		}
		out.Spaces = append(out.Spaces, spaceState{id, shown.Status, shown.Source, shown.Reason, at})
		switch shown.Status {
		case rules.Free:
			free++
		case rules.Occupied:
			occupied++
		}
		if known.ObservedAt != nil && (out.UpdatedAt == nil || known.ObservedAt.After(*out.UpdatedAt)) {
			out.UpdatedAt = known.ObservedAt
		}
		return nil
	})
	if err != nil {
		return nil, err
	}
	if !rules.Stale(out.UpdatedAt, now, p.limit()) {
		out.Free, out.Occupied = &free, &occupied
	}
	return out, nil
}

// saveChanges writes history for spaces whose shown state changed and reports
// whether there were any. The parking must be locked.
func saveChanges(ctx context.Context, tx pgx.Tx, states *statesOut) (bool, error) {
	n := len(states.Spaces)
	ids, shown, sources, reasons :=
		make([]int, n), make([]string, n), make([]string, n), make([]*string, n)
	for i, s := range states.Spaces {
		ids[i], shown[i], sources[i], reasons[i] = s.SpaceID, string(s.State), string(s.Source), s.Reason
	}
	tag, err := tx.Exec(ctx, `
		WITH changed AS (
			INSERT INTO space_state AS old (space_id, shown, source, reason)
			SELECT * FROM unnest($1::int[], $2::text[], $3::text[], $4::text[])
			ON CONFLICT (space_id) DO UPDATE
			SET shown = excluded.shown, source = excluded.source, reason = excluded.reason
			WHERE (old.shown, old.source, old.reason)
			      IS DISTINCT FROM (excluded.shown, excluded.source, excluded.reason)
			RETURNING space_id, shown, source, reason
		)
		INSERT INTO state_history (space_id, state, source, reason, started_at)
		SELECT space_id, shown, source, reason, $5 FROM changed`,
		ids, shown, sources, reasons, states.ServerTime)
	return tag.RowsAffected() > 0, err
}

func (s *Server) publishStates(states *statesOut) {
	s.hub.publish(parkingTopic(states.ParkingID), states)
}

func (s *Server) sweep(ctx context.Context) error {
	rows, err := s.db.Query(ctx, `SELECT id FROM parking ORDER BY id`)
	if err != nil {
		return err
	}
	ids, err := pgx.CollectRows(rows, pgx.RowTo[int])
	if err != nil {
		return err
	}
	for _, id := range ids {
		var states *statesOut
		var changed bool
		err := s.tx(ctx, func(tx pgx.Tx) error {
			p, err := lockParking(ctx, tx, id)
			if err != nil || p == nil {
				return err
			}
			if states, err = computeStates(ctx, tx, p, now()); err != nil {
				return err
			}
			changed, err = saveChanges(ctx, tx, states)
			return err
		})
		if err != nil {
			return err
		}
		if changed {
			s.publishStates(states)
		}
	}
	return nil
}

// The map and the schematic need no sign-in (FR-18).

func (s *Server) getParkings(w http.ResponseWriter, r *http.Request) error {
	ctx, now := r.Context(), now()
	rows, err := s.db.Query(ctx, selectParking+` ORDER BY id`)
	if err != nil {
		return err
	}
	parkings, err := pgx.CollectRows(rows, pgx.RowToAddrOfStructByPos[parking])
	if err != nil {
		return err
	}
	out := []parkingOut{}
	for _, p := range parkings {
		states, err := computeStates(ctx, s.db, p, now)
		if err != nil {
			return err
		}
		t, err := currentTariff(ctx, s.db, p.ID, now)
		if err != nil {
			return err
		}
		out = append(out, parkingOut{
			p.ID, p.Name, p.Lat, p.Lon, p.EntryMode, p.FreshnessLimitS, t.out(), states.summary,
		})
	}
	return reply(w, http.StatusOK, out)
}

func (s *Server) parkingFromPath(r *http.Request) (*parking, error) {
	id, err := pathID(r)
	if err != nil {
		return nil, err
	}
	p, err := findParking(r.Context(), s.db, id)
	if err == nil && p == nil {
		err = errNoParking
	}
	return p, err
}

func (s *Server) getLayout(w http.ResponseWriter, r *http.Request) error {
	p, err := s.parkingFromPath(r)
	if err != nil {
		return err
	}
	rows, err := s.db.Query(r.Context(), `
		SELECT id, label, map_x, map_y, distance_from_entrance_m
		FROM space WHERE parking_id = $1 ORDER BY id`, p.ID)
	if err != nil {
		return err
	}
	out, err := pgx.CollectRows(rows, pgx.RowToStructByPos[spaceOut])
	if err != nil {
		return err
	}
	return reply(w, http.StatusOK, out)
}

func (s *Server) getStates(w http.ResponseWriter, r *http.Request) error {
	p, err := s.parkingFromPath(r)
	if err != nil {
		return err
	}
	states, err := computeStates(r.Context(), s.db, p, now())
	if err != nil {
		return err
	}
	return reply(w, http.StatusOK, states)
}

// liveStates sends all states on connect, on every camera update and on every change.
func (s *Server) liveStates(w http.ResponseWriter, r *http.Request) error {
	id, err := pathID(r)
	if err != nil {
		return err
	}
	conn, err := accept(w, r)
	if err != nil {
		return nil // Accept has answered already.
	}
	defer conn.CloseNow()
	// Subscribe before reading, so that no change is lost in between.
	sub := s.hub.subscribe(parkingTopic(id))
	defer s.hub.unsubscribe(parkingTopic(id), sub)

	p, err := findParking(r.Context(), s.db, id)
	if err != nil {
		return closeFailed(conn, r, err)
	}
	if p == nil {
		_ = conn.Close(closeNotFound, "")
		return nil
	}
	states, err := computeStates(r.Context(), s.db, p, now())
	if err != nil {
		return closeFailed(conn, r, err)
	}
	stream(r.Context(), conn, sub, states)
	return nil
}
