package api

import (
	"context"
	"crypto/hmac"
	"crypto/rand"
	"crypto/sha256"
	_ "embed"
	"encoding/hex"
	"encoding/json"
	"fmt"
	"html/template"
	"io"
	"net/http"
	"strconv"
	"time"

	"github.com/jackc/pgx/v5"
)

// Payments follow section 7.3 of the architecture. A session becomes Paid only
// from the provider's signed webhook, and the database allows one live attempt
// per session.
const (
	paymentPending   = "pending"
	paymentSucceeded = "succeeded"
	paymentDeclined  = "declined"
	// The operator let the car out or closed the session without this payment.
	paymentCancelled = "cancelled"
)

type paymentOut struct {
	ID         int    `json:"id"`
	SessionID  int    `json:"session_id"`
	Amount     int    `json:"amount"`
	PaymentURL string `json:"payment_url"`
}

func (s *Server) startPayment(w http.ResponseWriter, r *http.Request, d *driver) error {
	id, err := pathID(r)
	if err != nil {
		return err
	}
	ctx := r.Context()
	out := paymentOut{SessionID: id}
	var providerID string
	err = s.tx(ctx, func(tx pgx.Tx) error {
		// The lock makes two quick taps run one after another.
		current, err := lockOwnSession(ctx, tx, id, d.ID)
		if err != nil {
			return err
		}
		switch current.State {
		case stateAwaitingPayment, statePaymentFailed:
		case stateOpen:
			return fail(http.StatusConflict, "Оплатить можно после выезда.")
		default:
			return fail(http.StatusConflict, "Эта стоянка уже оплачена.")
		}
		out.Amount = *current.Amount

		pending, err := orNil(&out.ID, tx.QueryRow(ctx, `
			SELECT id, provider_payment_id FROM payment
			WHERE session_id = $1 AND status = 'pending'`, id).Scan(&out.ID, &providerID))
		if err != nil || pending != nil {
			return err
		}
		var attempts int
		if err := tx.QueryRow(ctx,
			`SELECT count(*) FROM payment WHERE session_id = $1`, id).Scan(&attempts); err != nil {
			return err
		}
		key := fmt.Sprintf("%d:%d:%d", id, out.Amount, attempts+1)
		providerID = createProviderPayment()
		return tx.QueryRow(ctx, `
			INSERT INTO payment
				(session_id, provider_payment_id, idempotency_key, amount, status, created_at)
			VALUES ($1, $2, $3, $4, 'pending', $5) RETURNING id`,
			id, providerID, key, out.Amount, now()).Scan(&out.ID)
	})
	if err != nil {
		return err
	}
	scheme := "http"
	if r.TLS != nil || r.Header.Get("X-Forwarded-Proto") == "https" {
		scheme = "https"
	}
	out.PaymentURL = fmt.Sprintf("%s://%s/test-provider/%s", scheme, r.Host, providerID)
	return reply(w, http.StatusOK, out)
}

type webhookIn struct {
	PaymentID string `json:"payment_id"`
	Status    string `json:"status"`
}

func (s *Server) webhook(w http.ResponseWriter, r *http.Request) error {
	body, err := io.ReadAll(http.MaxBytesReader(w, r.Body, maxBody))
	if err != nil {
		return errBadRequest
	}
	if err := s.applyWebhook(r.Context(), body, r.Header.Get("X-Signature")); err != nil {
		return err
	}
	return noContent(w)
}

func (s *Server) applyWebhook(ctx context.Context, body []byte, signature string) error {
	if !hmac.Equal([]byte(sign(s.cfg.WebhookSecret, body)), []byte(signature)) {
		return fail(http.StatusUnauthorized, "Wrong signature")
	}
	var result webhookIn
	if json.Unmarshal(body, &result) != nil ||
		result.Status != paymentSucceeded && result.Status != paymentDeclined {
		return errBadRequest
	}
	var changed *session
	err := s.tx(ctx, func(tx pgx.Tx) error {
		current, err := findSession(ctx, tx, `
			JOIN payment p ON p.session_id = ps.id
			WHERE p.provider_payment_id = $1`+lockSession, result.PaymentID)
		if err != nil {
			return err
		}
		if current == nil {
			return fail(http.StatusNotFound, "Unknown payment")
		}
		at := now()
		tag, err := tx.Exec(ctx, `
			UPDATE payment SET status = $2, confirmed_at = $3
			WHERE provider_payment_id = $1 AND status = 'pending'`,
			result.PaymentID, result.Status, at)
		if err != nil || tag.RowsAffected() == 0 {
			return err // Without an error it is a duplicate, which changes nothing (FR-25).
		}
		changed = current
		if result.Status == paymentSucceeded {
			return allowExit(ctx, tx, current, barrierPaid, at, nil)
		}
		current.State = statePaymentFailed
		return updateSession(ctx, tx, current)
	})
	if err != nil {
		return err
	}
	if changed != nil {
		s.publishSession(ctx, changed)
	}
	return nil
}

// cancelPayment: otherwise the driver could still pay for a session that is already settled.
func cancelPayment(ctx context.Context, tx pgx.Tx, sessionID int, at time.Time) error {
	_, err := tx.Exec(ctx, `
		UPDATE payment SET status = $2, confirmed_at = $3
		WHERE session_id = $1 AND status = 'pending'`, sessionID, paymentCancelled, at)
	return err
}

// The rest of the file stands in for a payment provider in test mode. No card
// is asked for and no money moves. A real provider replaces it; the webhook stays.

// createProviderPayment returns the provider's payment id. It is random:
// whoever knows it can open the page.
func createProviderPayment() string {
	id := make([]byte, 16)
	_, _ = rand.Read(id) // Never fails.
	return hex.EncodeToString(id)
}

func sign(secret string, body []byte) string {
	mac := hmac.New(sha256.New, []byte(secret))
	mac.Write(body)
	return hex.EncodeToString(mac.Sum(nil))
}

//go:embed payment.html
var paymentHTML string

var paymentTemplate = template.Must(template.New("payment").Parse(paymentHTML))

func (s *Server) paymentPage(w http.ResponseWriter, r *http.Request) error {
	var amount int
	var status string
	found, err := orNil(&amount, s.db.QueryRow(r.Context(),
		`SELECT amount, status FROM payment WHERE provider_payment_id = $1`, r.PathValue("payment"),
	).Scan(&amount, &status))
	if err != nil {
		return err
	}
	if found == nil {
		return fail(http.StatusNotFound, "Платёж не найден.")
	}
	w.Header().Set("Content-Type", "text/html; charset=utf-8")
	return paymentTemplate.Execute(w, map[string]string{
		"ID": r.PathValue("payment"), "Amount": formatAmount(amount), "Status": status,
	})
}

// formatAmount writes 1000 as "1 000".
func formatAmount(amount int) string {
	text := strconv.Itoa(amount)
	for i := len(text) - 3; i > 0; i -= 3 {
		text = text[:i] + " " + text[i:]
	}
	return text
}

func (s *Server) finishPayment(w http.ResponseWriter, r *http.Request) error {
	id := r.PathValue("payment")
	// The same signed body that a real provider would send to the webhook.
	body, err := json.Marshal(webhookIn{id, r.PathValue("result")})
	if err != nil {
		return err
	}
	if err := s.applyWebhook(r.Context(), body, sign(s.cfg.WebhookSecret, body)); err != nil {
		return err
	}
	http.Redirect(w, r, "/test-provider/"+id, http.StatusSeeOther)
	return nil
}
