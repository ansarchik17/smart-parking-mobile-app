// Package api is the HTTP and WebSocket part of the backend. The endpoints are
// described in section 13 of docs/06-architecture/architecture.md.
package api

import (
	"context"
	"log/slog"
	"net/http"
	"time"

	"github.com/jackc/pgx/v5"
	"github.com/jackc/pgx/v5/pgconn"
	"github.com/jackc/pgx/v5/pgxpool"
)

// Config holds the settings that differ between the demo and a real server.
type Config struct {
	WebhookSecret string
	// DemoSMSCode, if set, replaces every SMS code. With it anyone can sign in
	// with any phone number.
	DemoSMSCode string
	// LiveCheck is how often a live channel checks that the operator is still logged in.
	LiveCheck time.Duration
}

// Server keeps the subscribers of live channels in memory, so only one copy of
// the backend may run, as planned for the pilot.
type Server struct {
	db  *pgxpool.Pool
	cfg Config
	hub *hub
}

func New(db *pgxpool.Pool, cfg Config) *Server {
	if cfg.LiveCheck == 0 {
		cfg.LiveCheck = 15 * time.Second
	}
	return &Server{db: db, cfg: cfg, hub: newHub()}
}

type route struct {
	pattern string
	handler http.Handler
}

func (s *Server) routes() []route {
	return []route{
		{"GET /health", handler(s.health)},
		{"GET /docs", handler(docsPage)},
		{"GET /openapi.json", handler(openAPI)},

		{"GET /api/v1/parkings", handler(s.getParkings)},
		{"GET /api/v1/parkings/{id}/layout", handler(s.getLayout)},
		{"GET /api/v1/parkings/{id}/states", handler(s.getStates)},
		{"GET /api/v1/parkings/{id}/live", handler(s.liveStates)},

		{"POST /api/v1/auth/sms", handler(s.requestSMSCode)},
		{"POST /api/v1/auth/sms/verify", handler(s.verifySMSCode)},
		{"POST /api/v1/auth/sign-out", s.forDriver(s.signOut)},
		{"GET /api/v1/me", s.forDriver(s.getMe)},
		{"POST /api/v1/me/vehicles", s.forDriver(s.addVehicle)},
		{"GET /api/v1/me/sessions", s.forDriver(s.getHistory)},
		{"GET /api/v1/me/sessions/current", s.forDriver(s.getCurrentSession)},
		{"GET /api/v1/me/live", handler(s.liveSession)},
		{"POST /api/v1/sessions/check-in", s.forDriver(s.checkIn)},
		{"POST /api/v1/sessions/{id}/check-out", s.forDriver(s.checkOut)},
		{"POST /api/v1/sessions/{id}/payments", s.forDriver(s.startPayment)},
		{"POST /api/v1/payments/webhook", handler(s.webhook)},

		{"POST /api/v1/auth/login", handler(s.login)},
		{"POST /api/v1/auth/logout", s.forOperator(s.logout)},
		{"GET /api/v1/parkings/{id}/closures", s.forOperator(s.getClosures)},
		{"POST /api/v1/closures", s.forOperator(s.closeSpaces)},
		{"DELETE /api/v1/closures/{id}", s.forOperator(s.removeClosure)},
		{"GET /api/v1/parkings/{id}/corrections", s.forOperator(s.getCorrections)},
		{"POST /api/v1/corrections", s.forOperator(s.correctState)},
		{"DELETE /api/v1/corrections/{id}", s.forOperator(s.removeCorrection)},
		{"GET /api/v1/parkings/{id}/sessions", s.forOperator(s.getSessions)},
		{"POST /api/v1/sessions/{id}/resolve", s.forOperator(s.resolveSession)},
		{"GET /api/v1/parkings/{id}/barrier", s.forOperator(s.getBarrierEvents)},
		{"PUT /api/v1/parkings/{id}/tariff", s.forOperator(s.setTariff)},
		{"GET /api/v1/audit", s.forOperator(s.getAudit)},
		{"GET /api/v1/reports/quality", s.forOperator(s.getQualityReport)},
		{"GET /api/v1/parkings/{id}/operator-live", handler(s.liveOperator)},

		{"POST /api/v1/ingest", s.forDevice(s.ingest)},

		{"GET /test-provider/{payment}", handler(s.paymentPage)},
		{"POST /test-provider/{payment}/{result}", handler(s.finishPayment)},
	}
}

// Handler serves the whole API.
func (s *Server) Handler() http.Handler {
	mux := http.NewServeMux()
	for _, r := range s.routes() {
		mux.Handle(r.pattern, r.handler)
	}
	return allowBrowsers(mux)
}

// allowBrowsers lets the app work as a web page from another address. Tokens go
// in a header, not in cookies, so other sites cannot act for a driver.
func allowBrowsers(next http.Handler) http.Handler {
	return http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		w.Header().Set("Access-Control-Allow-Origin", "*")
		if r.Method == http.MethodOptions {
			w.Header().Set("Access-Control-Allow-Methods", "GET, POST, PUT, DELETE")
			w.Header().Set("Access-Control-Allow-Headers", "Authorization, Content-Type")
			w.Header().Set("Access-Control-Max-Age", "600")
			w.WriteHeader(http.StatusNoContent)
			return
		}
		next.ServeHTTP(w, r)
	})
}

func (s *Server) health(w http.ResponseWriter, r *http.Request) error {
	if err := s.db.Ping(r.Context()); err != nil {
		return err
	}
	return reply(w, http.StatusOK, map[string]string{"status": "ok"})
}

// Run turns old data into Unknown every second (FR-03, FR-08) until ctx ends.
func (s *Server) Run(ctx context.Context) {
	ticker := time.NewTicker(time.Second)
	defer ticker.Stop()
	for {
		if err := s.sweep(ctx); err != nil && ctx.Err() == nil {
			// For example the database restarts. Keep trying.
			slog.Error("freshness check failed", "error", err)
		}
		select {
		case <-ctx.Done():
			return
		case <-ticker.C:
		}
	}
}

// querier is the pool or a transaction.
type querier interface {
	Exec(ctx context.Context, sql string, args ...any) (pgconn.CommandTag, error)
	Query(ctx context.Context, sql string, args ...any) (pgx.Rows, error)
	QueryRow(ctx context.Context, sql string, args ...any) pgx.Row
}

func (s *Server) tx(ctx context.Context, f func(tx pgx.Tx) error) error {
	return pgx.BeginFunc(ctx, s.db, f)
}

// now has the precision of the database, so a saved time equals the sent one.
func now() time.Time {
	return time.Now().UTC().Truncate(time.Microsecond)
}
