package store

import (
	"context"
	"crypto/sha256"
	"encoding/hex"
	"errors"
	"math"
	"strconv"
	"time"

	"github.com/jackc/pgx/v5"
	"github.com/jackc/pgx/v5/pgxpool"
	"golang.org/x/crypto/bcrypt"
)

const (
	PilotParkingID = 1
	PilotDeviceID  = "edge-01"

	MinPasswordLength = 10
	// MaxPasswordLength is in bytes, the limit of bcrypt.
	MaxPasswordLength = 72
)

// HashToken is how tokens are stored. They are long and random, so a plain hash is enough.
func HashToken(token string) string {
	sum := sha256.Sum256([]byte(token))
	return hex.EncodeToString(sum[:])
}

// Seed creates the pilot parking. It is safe to run again: existing data
// stays, only the device token is updated.
func Seed(ctx context.Context, db *pgxpool.Pool, deviceToken string) error {
	return pgx.BeginFunc(ctx, db, func(tx pgx.Tx) error {
		// The partner is not chosen yet: the place and the tariff are examples.
		tag, err := tx.Exec(ctx, `
			INSERT INTO parking (id, name, lat, lon, entry_mode)
			VALUES ($1, 'Пилотная парковка', 51.1283, 71.4305, 'plate')
			ON CONFLICT DO NOTHING`, PilotParkingID)
		if err != nil {
			return err
		}
		if tag.RowsAffected() > 0 {
			if err := seedLayout(ctx, tx); err != nil {
				return err
			}
		}
		_, err = tx.Exec(ctx, `
			INSERT INTO device (id, parking_id, token_hash) VALUES ($1, $2, $3)
			ON CONFLICT (id) DO UPDATE SET token_hash = excluded.token_hash`,
			PilotDeviceID, PilotParkingID, HashToken(deviceToken))
		return err
	})
}

// seedLayout adds the same layout as in the app's mock: rows A and B of 10 spaces.
func seedLayout(ctx context.Context, tx pgx.Tx) error {
	if _, err := tx.Exec(ctx, `
		INSERT INTO tariff (parking_id, price_per_hour, rounding_grace_min, valid_from)
		VALUES ($1, 500, 15, '2020-01-01T00:00:00Z')`, PilotParkingID); err != nil {
		return err
	}
	for r, row := range []struct {
		name string
		y    float64
	}{{"A", 0}, {"B", 122}} {
		for i := range 10 {
			if _, err := tx.Exec(ctx, `
				INSERT INTO space (id, parking_id, label, map_x, map_y, distance_from_entrance_m)
				VALUES ($1, $2, $3, $4, $5, $6)`,
				r*10+i+1, PilotParkingID, row.name+strconv.Itoa(i+1),
				float64(1+i*34), row.y, int(math.Round(6+float64(i)*3.4))); err != nil {
				return err
			}
		}
	}
	_, err := tx.Exec(ctx,
		`INSERT INTO closure (space_id, reason, opened_at) VALUES (5, 'Уборка снега', $1)`,
		time.Now())
	return err
}

// SetEntryMode chooses who records entry and exit: "plate" or "app" (AD-9).
func SetEntryMode(ctx context.Context, db *pgxpool.Pool, mode string) error {
	_, err := db.Exec(ctx, `UPDATE parking SET entry_mode = $1 WHERE id = $2`, mode, PilotParkingID)
	return err
}

// SaveOperator creates an operator of the pilot parking or changes the password.
func SaveOperator(ctx context.Context, db *pgxpool.Pool, login, password string) error {
	if len(password) < MinPasswordLength || len(password) > MaxPasswordLength {
		return errors.New("пароль должен быть длиной от 10 символов до 72 байт")
	}
	hash, err := bcrypt.GenerateFromPassword([]byte(password), bcrypt.DefaultCost)
	if err != nil {
		return err
	}
	return pgx.BeginFunc(ctx, db, func(tx pgx.Tx) error {
		var id int
		if err := tx.QueryRow(ctx, `
			INSERT INTO user_account (login, password_hash) VALUES ($1, $2)
			ON CONFLICT (login) DO UPDATE SET password_hash = excluded.password_hash
			RETURNING id`, login, string(hash)).Scan(&id); err != nil {
			return err
		}
		// Whoever knew the old password must log in again.
		if _, err := tx.Exec(ctx, `DELETE FROM user_token WHERE user_id = $1`, id); err != nil {
			return err
		}
		_, err := tx.Exec(ctx,
			`INSERT INTO user_parking (user_id, parking_id) VALUES ($1, $2) ON CONFLICT DO NOTHING`,
			id, PilotParkingID)
		return err
	})
}
