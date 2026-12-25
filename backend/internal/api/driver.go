package api

import (
	"context"
	"crypto/rand"
	"crypto/subtle"
	"encoding/base64"
	"fmt"
	"log/slog"
	"math/big"
	"net/http"
	"strings"
	"time"

	"github.com/jackc/pgx/v5"

	"github.com/ansarchik17/smart-parking-mobile-app/backend/internal/rules"
	"github.com/ansarchik17/smart-parking-mobile-app/backend/internal/store"
)

const (
	codeLifetime  = 5 * time.Minute
	resendAfter   = 30 * time.Second
	maxWrongCodes = 3
	lockTime      = 5 * time.Minute
)

var (
	errSignIn       = fail(http.StatusUnauthorized, "Сначала войдите по номеру.")
	errPhone        = fail(http.StatusUnprocessableEntity, "Проверьте номер телефона.")
	errPlate        = fail(http.StatusUnprocessableEntity, "Проверьте номер машины. Пример: 777ABA01.")
	errPhoneLocked  = fail(http.StatusTooManyRequests, "Слишком много неверных кодов. Попробуйте через 5 минут.")
	errFinishFirst  = fail(http.StatusConflict, "Сначала завершите стоянку.")
	errWrongCode    = fail(http.StatusBadRequest, "Неверный код. Проверьте SMS и введите ещё раз.")
	errExpiredCode  = fail(http.StatusBadRequest, "Код устарел. Запросите новый.")
	errPlateIsTaken = fail(http.StatusConflict, "Этот номер уже добавил другой водитель.")
)

type driver struct {
	ID    int
	Phone string
	Plate *string
}

type driverOut struct {
	Phone string  `json:"phone"`
	Plate *string `json:"plate"`
}

func findDriver(ctx context.Context, q querier, token string) (*driver, error) {
	var d driver
	return orNil(&d, q.QueryRow(ctx, `
		SELECT d.id, d.phone, v.plate
		FROM driver_token t
		JOIN driver d ON d.id = t.driver_id
		LEFT JOIN vehicle v ON v.driver_id = d.id
		WHERE t.token_hash = $1`, store.HashToken(token)).Scan(&d.ID, &d.Phone, &d.Plate))
}

func (s *Server) forDriver(
	next func(w http.ResponseWriter, r *http.Request, d *driver) error,
) http.Handler {
	return handler(func(w http.ResponseWriter, r *http.Request) error {
		d, err := findDriver(r.Context(), s.db, bearer(r))
		if err != nil {
			return err
		}
		if d == nil {
			return errSignIn
		}
		return next(w, r, d)
	})
}

func newToken() string {
	data := make([]byte, 32)
	_, _ = rand.Read(data) // Never fails.
	return base64.RawURLEncoding.EncodeToString(data)
}

// Sign-in by SMS code (FR-17)

type smsCode struct {
	Code           *string
	SentAt         time.Time
	ExpiresAt      time.Time
	FailedAttempts int
	LockedUntil    *time.Time
}

func lockSMSCode(ctx context.Context, tx pgx.Tx, phone string) (*smsCode, error) {
	var c smsCode
	return orNil(&c, tx.QueryRow(ctx, `
		SELECT code, sent_at, expires_at, failed_attempts, locked_until
		FROM sms_code WHERE phone = $1 FOR UPDATE`, phone,
	).Scan(&c.Code, &c.SentAt, &c.ExpiresAt, &c.FailedAttempts, &c.LockedUntil))
}

func (c *smsCode) locked(now time.Time) bool {
	return c != nil && c.LockedUntil != nil && c.LockedUntil.After(now)
}

type smsIn struct {
	Phone string `json:"phone"`
}

func (b smsIn) valid() bool { return true }

func (s *Server) requestSMSCode(w http.ResponseWriter, r *http.Request) error {
	body, err := read[smsIn](w, r)
	if err != nil {
		return err
	}
	phone, ok := rules.NormalizePhone(body.Phone)
	if !ok {
		return errPhone
	}
	code := s.cfg.DemoSMSCode
	if code == "" {
		n, err := rand.Int(rand.Reader, big.NewInt(10_000))
		if err != nil {
			return err
		}
		code = fmt.Sprintf("%04d", n)
	}
	ctx := r.Context()
	err = s.tx(ctx, func(tx pgx.Tx) error {
		now := now()
		old, err := lockSMSCode(ctx, tx, phone)
		if err != nil {
			return err
		}
		if old.locked(now) {
			return errPhoneLocked
		}
		if old != nil && old.Code != nil && now.Sub(old.SentAt) < resendAfter {
			return fail(http.StatusTooManyRequests,
				"Код уже отправлен. Новый можно запросить через 30 секунд.")
		}
		// Wrong attempts are kept: a new code must not give new guesses.
		_, err = tx.Exec(ctx, `
			INSERT INTO sms_code (phone, code, sent_at, expires_at) VALUES ($1, $2, $3, $4)
			ON CONFLICT (phone) DO UPDATE
			SET code = excluded.code, sent_at = excluded.sent_at, expires_at = excluded.expires_at`,
			phone, code, now, now.Add(codeLifetime))
		return err
	})
	if err != nil {
		return err
	}
	// No SMS provider is chosen yet, so the code goes to the server log.
	slog.Info("SMS with a sign-in code", "phone", phone, "code", code)
	return noContent(w)
}

type verifyIn struct {
	Phone   string `json:"phone"`
	Code    string `json:"code"`
	Consent bool   `json:"consent"`
}

// A driver cannot sign in without agreeing to data processing (NFR-05).
func (b verifyIn) valid() bool { return b.Consent }

type signedInOut struct {
	Token  string    `json:"token"`
	Driver driverOut `json:"driver"`
}

func (s *Server) verifySMSCode(w http.ResponseWriter, r *http.Request) error {
	body, err := read[verifyIn](w, r)
	if err != nil {
		return err
	}
	phone, ok := rules.NormalizePhone(body.Phone)
	if !ok {
		return errPhone
	}
	ctx := r.Context()
	out := signedInOut{Token: newToken(), Driver: driverOut{Phone: phone}}
	wrong := false
	err = s.tx(ctx, func(tx pgx.Tx) error {
		now := now()
		saved, err := lockSMSCode(ctx, tx, phone)
		if err != nil {
			return err
		}
		if saved.locked(now) {
			return errPhoneLocked
		}
		if saved == nil || saved.Code == nil || saved.ExpiresAt.Before(now) {
			return errExpiredCode
		}
		if subtle.ConstantTimeCompare([]byte(*saved.Code), []byte(strings.TrimSpace(body.Code))) == 0 {
			// Not returned as an error here: the attempt must be saved.
			wrong = true
			if saved.FailedAttempts+1 >= maxWrongCodes {
				_, err = tx.Exec(ctx, `
					UPDATE sms_code SET failed_attempts = 0, code = NULL, locked_until = $2
					WHERE phone = $1`, phone, now.Add(lockTime))
			} else {
				_, err = tx.Exec(ctx, `
					UPDATE sms_code SET failed_attempts = failed_attempts + 1 WHERE phone = $1`, phone)
			}
			return err
		}
		if _, err := tx.Exec(ctx, `
			UPDATE sms_code SET code = NULL, failed_attempts = 0, locked_until = NULL
			WHERE phone = $1`, phone); err != nil {
			return err
		}
		if _, err := tx.Exec(ctx, `
			INSERT INTO driver (phone, consent_at, created_at) VALUES ($1, $2, $2)
			ON CONFLICT DO NOTHING`, phone, now); err != nil {
			return err
		}
		if _, err := tx.Exec(ctx, `
			INSERT INTO driver_token (token_hash, driver_id, created_at)
			SELECT $1, id, $3 FROM driver WHERE phone = $2`,
			store.HashToken(out.Token), phone, now); err != nil {
			return err
		}
		return tx.QueryRow(ctx, `
			SELECT v.plate FROM driver d LEFT JOIN vehicle v ON v.driver_id = d.id
			WHERE d.phone = $1`, phone).Scan(&out.Driver.Plate)
	})
	if err != nil {
		return err
	}
	if wrong {
		return errWrongCode
	}
	return reply(w, http.StatusOK, out)
}

func (s *Server) signOut(w http.ResponseWriter, r *http.Request, d *driver) error {
	active, err := activeByDriver(r.Context(), s.db, d.ID)
	if err != nil {
		return err
	}
	if active != nil {
		return errFinishFirst
	}
	if _, err := s.db.Exec(r.Context(),
		`DELETE FROM driver_token WHERE token_hash = $1`, store.HashToken(bearer(r))); err != nil {
		return err
	}
	return noContent(w)
}

// Account

func (s *Server) getMe(w http.ResponseWriter, _ *http.Request, d *driver) error {
	return reply(w, http.StatusOK, driverOut{d.Phone, d.Plate})
}

type vehicleIn struct {
	Plate string `json:"plate"`
}

func (b vehicleIn) valid() bool { return true }

// addVehicle sets the driver's plate. If the car is already inside, links its session.
func (s *Server) addVehicle(w http.ResponseWriter, r *http.Request, d *driver) error {
	body, err := read[vehicleIn](w, r)
	if err != nil {
		return err
	}
	plate, ok := rules.NormalizePlate(body.Plate)
	if !ok {
		return errPlate
	}
	ctx := r.Context()
	err = s.tx(ctx, func(tx pgx.Tx) error {
		active, err := activeByDriver(ctx, tx, d.ID)
		if err != nil {
			return err
		}
		if active != nil {
			return errFinishFirst
		}
		if _, err := tx.Exec(ctx, `
			INSERT INTO vehicle (driver_id, plate) VALUES ($1, $2)
			ON CONFLICT (driver_id) DO UPDATE SET plate = excluded.plate`, d.ID, plate); err != nil {
			if isUniqueViolation(err) {
				return errPlateIsTaken
			}
			return err
		}
		_, err = tx.Exec(ctx, `
			UPDATE parking_session SET driver_id = $1
			WHERE plate = $2 AND driver_id IS NULL AND state IN `+activeStates, d.ID, plate)
		return err
	})
	if err != nil {
		return err
	}
	s.publishToDriver(ctx, d.ID)
	return reply(w, http.StatusOK, driverOut{d.Phone, &plate})
}

// Sessions

func (s *Server) getCurrentSession(w http.ResponseWriter, r *http.Request, d *driver) error {
	message, err := driverMessage(r.Context(), s.db, d.ID)
	if err != nil {
		return err
	}
	return reply(w, http.StatusOK, message.Session)
}

// getHistory lists finished sessions, newest first (FR-26). The operator can
// close a session that has no amount; such sessions are left out.
func (s *Server) getHistory(w http.ResponseWriter, r *http.Request, d *driver) error {
	list, err := listSessions(r.Context(), s.db, `
		WHERE ps.driver_id = $1 AND ps.state IN ('paid', 'closed') AND ps.amount IS NOT NULL
		ORDER BY ps.id DESC LIMIT 100`, d.ID)
	if err != nil {
		return err
	}
	out := []sessionOut{}
	for _, item := range list {
		out = append(out, item.out())
	}
	return reply(w, http.StatusOK, out)
}

type checkInIn struct {
	ParkingID int `json:"parking_id"`
}

func (b checkInIn) valid() bool { return b.ParkingID != 0 }

func (s *Server) checkIn(w http.ResponseWriter, r *http.Request, d *driver) error {
	body, err := read[checkInIn](w, r)
	if err != nil {
		return err
	}
	ctx := r.Context()
	var current *session
	err = s.tx(ctx, func(tx pgx.Tx) error {
		p, err := lockParking(ctx, tx, body.ParkingID)
		if err != nil {
			return err
		}
		if p == nil {
			return errNoParking
		}
		if p.EntryMode != entryByApp {
			return fail(http.StatusConflict, "Здесь въезд отмечает камера.")
		}
		if d.Plate == nil {
			return fail(http.StatusConflict, "Добавьте номер машины.")
		}
		// A repeated tap returns the session that is already open.
		if current, err = activeByDriver(ctx, tx, d.ID); err != nil || current != nil {
			return err
		}
		at := now()
		current = &session{
			ParkingID: p.ID, DriverID: &d.ID, Plate: d.Plate, EntryMethod: entryByApp,
			EntryAt: &at, State: stateOpen,
		}
		return insertSession(ctx, tx, current)
	})
	if err != nil {
		return err
	}
	s.publishSession(ctx, current)
	return reply(w, http.StatusOK, current.out())
}

// lockOwnSession never shows a session of another driver.
func lockOwnSession(ctx context.Context, tx pgx.Tx, id, driverID int) (*session, error) {
	found, err := findSession(ctx, tx,
		`WHERE ps.id = $1 AND ps.driver_id = $2`+lockSession, id, driverID)
	if err == nil && found == nil {
		err = errNoSession
	}
	return found, err
}

func (s *Server) checkOut(w http.ResponseWriter, r *http.Request, d *driver) error {
	id, err := pathID(r)
	if err != nil {
		return err
	}
	ctx := r.Context()
	var current *session
	exited := false
	err = s.tx(ctx, func(tx pgx.Tx) error {
		if current, err = lockOwnSession(ctx, tx, id, d.ID); err != nil {
			return err
		}
		if current.EntryMethod != entryByApp {
			return fail(http.StatusConflict, "Здесь выезд отмечает камера.")
		}
		if current.State != stateOpen {
			return nil // A repeated tap.
		}
		exited = true
		return recordExit(ctx, tx, current, now())
	})
	if err != nil {
		return err
	}
	if exited {
		s.publishSession(ctx, current)
	}
	return reply(w, http.StatusOK, current.out())
}

// liveSession sends the driver's current session on connect and on every change.
func (s *Server) liveSession(w http.ResponseWriter, r *http.Request) error {
	conn, err := accept(w, r)
	if err != nil {
		return nil // Accept has answered already.
	}
	defer conn.CloseNow()
	ctx := r.Context()
	d, err := findDriver(ctx, s.db, receiveToken(ctx, conn))
	if err != nil {
		return closeFailed(conn, r, err)
	}
	if d == nil {
		_ = conn.Close(closeUnauthorized, "")
		return nil
	}
	// Subscribe before reading, so that no change is lost in between.
	sub := s.hub.subscribe(driverTopic(d.ID))
	defer s.hub.unsubscribe(driverTopic(d.ID), sub)
	message, err := driverMessage(ctx, s.db, d.ID)
	if err != nil {
		return closeFailed(conn, r, err)
	}
	stream(ctx, conn, sub, message)
	return nil
}
