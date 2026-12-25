package api

import (
	"bytes"
	"context"
	"encoding/json"
	"io"
	"log/slog"
	"net/http"
	"net/http/httptest"
	"os"
	"slices"
	"strings"
	"testing"
	"time"

	"github.com/coder/websocket"
	"github.com/jackc/pgx/v5/pgxpool"

	"github.com/ansarchik17/smart-parking-mobile-app/backend/internal/store"
)

// These tests run against a real PostgreSQL. Its address is in
// PARKIT_TEST_DATABASE_URL. The database is wiped before every test.

const (
	deviceToken      = "test-device-token"
	webhookSecret    = "test-webhook-secret"
	operatorLogin    = "aigerim"
	operatorPassword = "correct horse"
	plate            = "777ABA01"
	otherPlate       = "001AAA01"
	phone            = "+77011234567"
	otherPhone       = "+77017654321"
)

var testDB *pgxpool.Pool

func TestMain(m *testing.M) {
	slog.SetDefault(slog.New(slog.DiscardHandler))
	url := os.Getenv("PARKIT_TEST_DATABASE_URL")
	if url == "" {
		url = "postgres://parkit:parkit@localhost:5432/parkit_test"
	}
	var err error
	if testDB, err = store.Open(context.Background(), url); err != nil {
		println("test database:", err.Error())
		os.Exit(1)
	}
	code := m.Run()
	testDB.Close()
	os.Exit(code)
}

type object = map[string]any

// app is a running backend with an empty pilot parking.
type app struct {
	t   *testing.T
	url string
}

func start(t *testing.T) *app {
	t.Helper()
	ctx, stop := context.WithCancel(context.Background())
	a := &app{t: t}
	a.exec(`DO $$ BEGIN
		EXECUTE (SELECT 'TRUNCATE ' || string_agg(quote_ident(tablename), ', ') || ' RESTART IDENTITY'
		         FROM pg_tables WHERE schemaname = 'public' AND tablename <> 'schema_migration');
		END $$`)
	if err := store.Seed(ctx, testDB, deviceToken); err != nil {
		t.Fatal(err)
	}
	server := New(testDB, Config{
		WebhookSecret: webhookSecret, DemoSMSCode: "1234", LiveCheck: 50 * time.Millisecond,
	})
	stopped := make(chan struct{})
	go func() {
		server.Run(ctx)
		close(stopped)
	}()
	web := httptest.NewServer(server.Handler())
	a.url = web.URL
	t.Cleanup(func() {
		web.Close()
		stop()
		<-stopped // The next test wipes the tables.
	})
	return a
}

func (a *app) exec(sql string, args ...any) {
	a.t.Helper()
	if _, err := testDB.Exec(context.Background(), sql, args...); err != nil {
		a.t.Fatal(err)
	}
}

func queryOne[T any](a *app, sql string, args ...any) T {
	a.t.Helper()
	var value T
	if err := testDB.QueryRow(context.Background(), sql, args...).Scan(&value); err != nil {
		a.t.Fatal(err)
	}
	return value
}

type answer struct {
	t      *testing.T
	Status int
	Body   []byte
}

// call sends a request. The token may be empty, the body nil or raw bytes.
func (a *app) call(method, path, token string, body any, headers ...string) answer {
	a.t.Helper()
	data, raw := body.([]byte)
	if !raw && body != nil {
		var err error
		if data, err = json.Marshal(body); err != nil {
			a.t.Fatal(err)
		}
	}
	if !strings.HasPrefix(path, "http") {
		path = a.url + path
	}
	request, err := http.NewRequest(method, path, bytes.NewReader(data))
	if err != nil {
		a.t.Fatal(err)
	}
	if token != "" {
		request.Header.Set("Authorization", "Bearer "+token)
	}
	for i := 0; i < len(headers); i += 2 {
		request.Header.Set(headers[i], headers[i+1])
	}
	response, err := http.DefaultClient.Do(request)
	if err != nil {
		a.t.Fatal(err)
	}
	defer response.Body.Close()
	data, err = io.ReadAll(response.Body)
	if err != nil {
		a.t.Fatal(err)
	}
	return answer{a.t, response.StatusCode, data}
}

func (a *app) get(path, token string) answer {
	a.t.Helper()
	return a.call(http.MethodGet, path, token, nil)
}

func (a *app) post(path, token string, body any) answer {
	a.t.Helper()
	return a.call(http.MethodPost, path, token, body)
}

func (r answer) want(status int) answer {
	r.t.Helper()
	if r.Status != status {
		r.t.Fatalf("status %d, want %d: %s", r.Status, status, r.Body)
	}
	return r
}

func decode[T any](r answer) T {
	r.t.Helper()
	r.want2xx()
	var value T
	if err := json.Unmarshal(r.Body, &value); err != nil {
		r.t.Fatalf("%v: %s", err, r.Body)
	}
	return value
}

func (r answer) want2xx() {
	r.t.Helper()
	if r.Status < 200 || r.Status > 299 {
		r.t.Fatalf("status %d: %s", r.Status, r.Body)
	}
}

func equal[T comparable](t *testing.T, what string, got, want T) {
	t.Helper()
	if got != want {
		t.Fatalf("%s: got %v, want %v", what, got, want)
	}
}

func equalList[T comparable](t *testing.T, what string, got []T, want ...T) {
	t.Helper()
	if !slices.Equal(got, want) {
		t.Fatalf("%s: got %v, want %v", what, got, want)
	}
}

// value shows a pointer in messages and comparisons, nil as "none".
func value[T any](p *T) any {
	if p == nil {
		return "none"
	}
	return *p
}

func ago(d time.Duration) time.Time { return time.Now().UTC().Add(-d) }

// The camera

func seen(spaceID int, state string, age time.Duration) object {
	return object{"space_id": spaceID, "state": state, "observed_at": ago(age)}
}

// gate is a car at the entry or the exit. An empty plate was not recognized.
func gate(direction, plate string, age time.Duration) object {
	event := object{"direction": direction, "recognized": plate != "", "occurred_at": ago(age)}
	if plate != "" {
		event["plate_text"] = plate
	}
	return event
}

func (a *app) see(observations ...object) ingestOut {
	a.t.Helper()
	return decode[ingestOut](a.post("/api/v1/ingest", deviceToken,
		object{"device_id": store.PilotDeviceID, "observations": observations}))
}

func (a *app) pass(events ...object) {
	a.t.Helper()
	decode[ingestOut](a.post("/api/v1/ingest", deviceToken,
		object{"device_id": store.PilotDeviceID, "gate_events": events}))
}

// People

// signIn returns the token of a driver. Without a plate the driver has no car.
func (a *app) signIn(phone, plate string) string {
	a.t.Helper()
	a.post("/api/v1/auth/sms", "", object{"phone": phone}).want(204)
	token := decode[struct{ Token string }](a.post("/api/v1/auth/sms/verify", "",
		object{"phone": phone, "code": "1234", "consent": true})).Token
	if plate != "" {
		a.post("/api/v1/me/vehicles", token, object{"plate": plate}).want(200)
	}
	return token
}

// operator returns the token of a new operator of the pilot parking.
func (a *app) operator() string {
	a.t.Helper()
	err := store.SaveOperator(context.Background(), testDB, operatorLogin, operatorPassword)
	if err != nil {
		a.t.Fatal(err)
	}
	return a.logIn()
}

func (a *app) logIn() string {
	a.t.Helper()
	return decode[loggedInOut](a.post("/api/v1/auth/login", "",
		object{"login": operatorLogin, "password": operatorPassword})).Token
}

// Live channels

type channel struct {
	t    *testing.T
	conn *websocket.Conn
}

// listen opens a live channel. The token may be empty.
func (a *app) listen(path, token string) channel {
	a.t.Helper()
	ctx, cancel := context.WithTimeout(context.Background(), 5*time.Second)
	defer cancel()
	conn, _, err := websocket.Dial(ctx, a.url+path, nil)
	if err != nil {
		a.t.Fatal(err)
	}
	a.t.Cleanup(func() { conn.CloseNow() })
	if token != "" {
		data, _ := json.Marshal(object{"token": token})
		if err := conn.Write(ctx, websocket.MessageText, data); err != nil {
			a.t.Fatal(err)
		}
	}
	return channel{a.t, conn}
}

func (c channel) read() ([]byte, error) {
	ctx, cancel := context.WithTimeout(context.Background(), 5*time.Second)
	defer cancel()
	_, data, err := c.conn.Read(ctx)
	return data, err
}

func receive[T any](c channel) T {
	c.t.Helper()
	data, err := c.read()
	if err != nil {
		c.t.Fatal(err)
	}
	var message T
	if err := json.Unmarshal(data, &message); err != nil {
		c.t.Fatal(err)
	}
	return message
}

func (c channel) wantClosed(code websocket.StatusCode) {
	c.t.Helper()
	data, err := c.read()
	if err == nil {
		c.t.Fatalf("got a message: %s", data)
	}
	equal(c.t, "close code", websocket.CloseStatus(err), code)
}
