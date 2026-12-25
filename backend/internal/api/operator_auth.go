package api

import (
	"context"
	"net/http"
	"time"

	"github.com/jackc/pgx/v5"
	"golang.org/x/crypto/bcrypt"

	"github.com/ansarchik17/smart-parking-mobile-app/backend/internal/store"
)

// Operator login (FR-31, NFR-10).
const (
	idleTimeout       = 15 * time.Minute
	maxWrongPasswords = 5
)

var (
	errNoAccess      = fail(http.StatusForbidden, "Нет доступа к этой парковке.")
	errWrongPassword = fail(http.StatusUnauthorized, "Неверный логин или пароль.")
	errLoginAgain    = fail(http.StatusUnauthorized, "Сессия закончилась. Войдите снова.")
)

// noUserHash is checked for unknown logins, so that the answer takes the same time.
var noUserHash, _ = bcrypt.GenerateFromPassword([]byte("no such user"), bcrypt.DefaultCost)

type loginIn struct {
	Login    string `json:"login"`
	Password string `json:"password"`
}

func (b loginIn) valid() bool { return b.Login != "" && b.Password != "" }

type loggedInOut struct {
	Token      string `json:"token"`
	ParkingIDs []int  `json:"parking_ids"`
}

func (s *Server) login(w http.ResponseWriter, r *http.Request) error {
	body, err := read[loginIn](w, r)
	if err != nil {
		return err
	}
	ctx := r.Context()
	out := loggedInOut{Token: newToken()}
	wrong := false
	err = s.tx(ctx, func(tx pgx.Tx) error {
		now := now()
		var id, failed int
		var hash string
		var lockedUntil *time.Time
		user, err := orNil(&id, tx.QueryRow(ctx, `
			SELECT id, password_hash, failed_attempts, locked_until
			FROM user_account WHERE login = $1 FOR UPDATE`, body.Login,
		).Scan(&id, &hash, &failed, &lockedUntil))
		if err != nil {
			return err
		}
		if lockedUntil != nil && lockedUntil.After(now) {
			return fail(http.StatusTooManyRequests, "Слишком много попыток. Попробуйте через 5 минут.")
		}
		if user == nil {
			hash = string(noUserHash)
		}
		matches := bcrypt.CompareHashAndPassword([]byte(hash), []byte(body.Password)) == nil
		if user == nil {
			return errWrongPassword
		}
		if !matches {
			// Not returned as an error here: the attempt must be saved.
			wrong = true
			failed, lockedUntil = failed+1, nil
			if failed >= maxWrongPasswords {
				until := now.Add(lockTime)
				failed, lockedUntil = 0, &until
			}
			_, err := tx.Exec(ctx, `
				UPDATE user_account SET failed_attempts = $2, locked_until = $3 WHERE id = $1`,
				id, failed, lockedUntil)
			return err
		}
		if _, err := tx.Exec(ctx, `
			UPDATE user_account SET failed_attempts = 0, locked_until = NULL WHERE id = $1`, id,
		); err != nil {
			return err
		}
		if _, err := tx.Exec(ctx, `DELETE FROM user_token WHERE last_used_at < $1`,
			now.Add(-idleTimeout)); err != nil {
			return err
		}
		if _, err := tx.Exec(ctx,
			`INSERT INTO user_token (token_hash, user_id, last_used_at) VALUES ($1, $2, $3)`,
			store.HashToken(out.Token), id, now); err != nil {
			return err
		}
		rows, err := tx.Query(ctx,
			`SELECT parking_id FROM user_parking WHERE user_id = $1 ORDER BY parking_id`, id)
		if err != nil {
			return err
		}
		out.ParkingIDs, err = pgx.CollectRows(rows, pgx.RowTo[int])
		return err
	})
	if err != nil {
		return err
	}
	if wrong {
		return errWrongPassword
	}
	return reply(w, http.StatusOK, out)
}

type operator struct {
	ID int
}

// findOperator does not count as activity, so an open live channel cannot keep
// a session alive.
func findOperator(ctx context.Context, q querier, token string) (*operator, error) {
	var op operator
	return orNil(&op, q.QueryRow(ctx,
		`SELECT user_id FROM user_token WHERE token_hash = $1 AND last_used_at > $2`,
		store.HashToken(token), now().Add(-idleTimeout)).Scan(&op.ID))
}

func (s *Server) forOperator(
	next func(w http.ResponseWriter, r *http.Request, op *operator) error,
) http.Handler {
	return handler(func(w http.ResponseWriter, r *http.Request) error {
		var op operator
		now := now()
		found, err := orNil(&op, s.db.QueryRow(r.Context(), `
			UPDATE user_token SET last_used_at = $2
			WHERE token_hash = $1 AND last_used_at > $3 RETURNING user_id`,
			store.HashToken(bearer(r)), now, now.Add(-idleTimeout)).Scan(&op.ID))
		if err != nil {
			return err
		}
		if found == nil {
			return errLoginAgain
		}
		return next(w, r, found)
	})
}

func (s *Server) logout(w http.ResponseWriter, r *http.Request, _ *operator) error {
	if _, err := s.db.Exec(r.Context(),
		`DELETE FROM user_token WHERE token_hash = $1`, store.HashToken(bearer(r))); err != nil {
		return err
	}
	return noContent(w)
}

func hasAccess(ctx context.Context, q querier, op *operator, parkingID int) (bool, error) {
	var ok bool
	err := q.QueryRow(ctx,
		`SELECT EXISTS (SELECT 1 FROM user_parking WHERE user_id = $1 AND parking_id = $2)`,
		op.ID, parkingID).Scan(&ok)
	return ok, err
}

func requireAccess(ctx context.Context, q querier, op *operator, parkingID int) error {
	ok, err := hasAccess(ctx, q, op, parkingID)
	if err == nil && !ok {
		err = errNoAccess
	}
	return err
}

// lockWithAccess starts every change by an operator.
func lockWithAccess(
	ctx context.Context, tx pgx.Tx, op *operator, parkingID int,
) (*parking, error) {
	if err := requireAccess(ctx, tx, op, parkingID); err != nil {
		return nil, err
	}
	return lockParking(ctx, tx, parkingID)
}

// lockByRow is lockWithAccess for the parking of some other row. The query
// returns the parking id. A missing row looks like a foreign one.
func lockByRow(
	ctx context.Context, tx pgx.Tx, op *operator, query string, id int,
) (*parking, error) {
	var parkingID int
	found, err := orNil(&parkingID, tx.QueryRow(ctx, query, id).Scan(&parkingID))
	if err != nil {
		return nil, err
	}
	if found == nil {
		return nil, errNoAccess
	}
	return lockWithAccess(ctx, tx, op, parkingID)
}
