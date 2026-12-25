package api

import (
	"encoding/json"
	"fmt"
	"path"
	"strings"
	"sync"
	"testing"
	"time"

	"github.com/ansarchik17/smart-parking-mobile-app/backend/internal/store"
)

// current returns nil if the driver has no session.
func (a *app) current(token string) *sessionOut {
	a.t.Helper()
	return decode[*sessionOut](a.get("/api/v1/me/sessions/current", token))
}

func (a *app) payURL(token string, sessionID int) string {
	a.t.Helper()
	return decode[struct {
		URL string `json:"payment_url"`
	}](a.post(fmt.Sprintf("/api/v1/sessions/%d/payments", sessionID), token, nil)).URL
}

func (a *app) webhook(paymentID, status, signature string) int {
	a.t.Helper()
	body, _ := json.Marshal(object{"payment_id": paymentID, "status": status})
	if signature == "" {
		signature = sign(webhookSecret, body)
	}
	return a.call("POST", "/api/v1/payments/webhook", "", body, "X-Signature", signature).Status
}

// due is a driver at the exit who owes 1000 after 2 h 10 min.
func (a *app) due() (token string, sessionID int) {
	a.t.Helper()
	token = a.signIn(phone, plate)
	a.pass(gate("in", plate, 130*time.Minute+5*time.Second), gate("out", plate, 0))
	s := a.current(token)
	equal(a.t, "state", s.State, stateAwaitingPayment)
	equal(a.t, "minutes", value(s.DurationMin), any(130))
	equal(a.t, "amount", value(s.Amount), any(1000))
	return token, s.SessionID
}

func wantText(t *testing.T, r answer, text string) {
	t.Helper()
	if !strings.Contains(string(r.Body), text) {
		t.Fatalf("no %q in %s", text, r.Body)
	}
}

func TestPlateEntryExitAndPayment(t *testing.T) {
	a := start(t)
	token, id := a.due()
	url := a.payURL(token, id)
	wantText(t, a.get(url, ""), "1 000 ₸")
	wantText(t, a.post(url+"/succeeded", "", nil), "Оплата прошла")
	equal(t, "state", a.current(token).State, statePaid)
	a.post(fmt.Sprintf("/api/v1/sessions/%d/payments", id), token, nil).want(409)

	// The car leaves, and the camera reads it twice.
	a.pass(gate("out", plate, 0))
	a.pass(gate("out", plate, 0))
	if s := a.current(token); s != nil {
		t.Fatalf("still has a session: %+v", s)
	}
	history := decode[[]sessionOut](a.get("/api/v1/me/sessions", token))
	equal(t, "history", len(history), 1)
	equal(t, "session", history[0].SessionID, id)
	equal(t, "state", history[0].State, stateClosed)
	equal(t, "amount", value(history[0].Amount), any(1000))
}

func TestDeclinedPaymentCanBeRepeated(t *testing.T) {
	a := start(t)
	token, id := a.due()
	first := a.payURL(token, id)
	wantText(t, a.post(first+"/declined", "", nil), "Банк отклонил")
	equal(t, "state", a.current(token).State, statePaymentFailed)
	second := a.payURL(token, id)
	if first == second {
		t.Fatal("the declined payment was reused")
	}
	a.post(second+"/succeeded", "", nil).want(200)
	equal(t, "state", a.current(token).State, statePaid)
}

func TestNeverChargedTwice(t *testing.T) {
	a := start(t)
	token, id := a.due()
	urls := make([]string, 5)
	var wg sync.WaitGroup
	for i := range urls {
		wg.Go(func() {
			var out struct {
				URL string `json:"payment_url"`
			}
			answer := a.post(fmt.Sprintf("/api/v1/sessions/%d/payments", id), token, nil)
			_ = json.Unmarshal(answer.Body, &out)
			urls[i] = out.URL
		})
	}
	wg.Wait()
	for _, url := range urls {
		if url == "" || url != urls[0] {
			t.Fatalf("different payments: %q", urls)
		}
	}
	payment := path.Base(urls[0])
	equal(t, "webhook", a.webhook(payment, "succeeded", ""), 204)
	equal(t, "repeated", a.webhook(payment, "succeeded", ""), 204)
	equal(t, "late decline", a.webhook(payment, "declined", ""), 204)
	equal(t, "state", a.current(token).State, statePaid)
	equal(t, "payments", queryOne[int](a, `SELECT count(*) FROM payment`), 1)
	equal(t, "barrier", queryOne[int](a, `SELECT count(*) FROM barrier_event`), 1)
}

func TestWebhookChecksTheSignature(t *testing.T) {
	a := start(t)
	token, id := a.due()
	payment := path.Base(a.payURL(token, id))
	equal(t, "status", a.webhook(payment, "succeeded", strings.Repeat("0", 64)), 401)
	equal(t, "state", a.current(token).State, stateAwaitingPayment)
}

func TestShortStayIsFree(t *testing.T) {
	a := start(t)
	token := a.signIn(phone, plate)
	a.pass(gate("in", plate, 10*time.Minute), gate("out", plate, 0))
	equal(t, "state", a.current(token).State, statePaid)
	equal(t, "amount", value(a.current(token).Amount), any(0))
}

func TestResentAndRepeatedGateEventsOpenOneSession(t *testing.T) {
	a := start(t)
	event := gate("in", plate, 5*time.Minute)
	a.pass(event)
	a.pass(event, gate("in", plate, 4*time.Minute))
	equal(t, "sessions", queryOne[int](a, `SELECT count(*) FROM parking_session`), 1)
}

func TestProblemEventsNeedReview(t *testing.T) {
	for name, event := range map[string]object{
		"entry not read":     gate("in", "", 0),
		"exit not read":      gate("out", "", 0),
		"exit without entry": gate("out", plate, 0),
		"not a plate":        gate("in", "not a plate", 0),
	} {
		t.Run(name, func(t *testing.T) {
			a := start(t)
			a.pass(event)
			equal(t, "state", queryOne[string](a,
				`SELECT string_agg(state, ',') FROM parking_session`), stateNeedsReview)
		})
	}
}

func TestOtherDriversSessionIsHidden(t *testing.T) {
	a := start(t)
	_, id := a.due()
	other := a.signIn(otherPhone, otherPlate)
	if s := a.current(other); s != nil {
		t.Fatalf("sees %+v", s)
	}
	a.post(fmt.Sprintf("/api/v1/sessions/%d/payments", id), other, nil).want(404)
	a.post(fmt.Sprintf("/api/v1/sessions/%d/check-out", id), other, nil).want(404)
}

func TestCheckInAndOutFromTheApp(t *testing.T) {
	a := start(t)
	if err := store.SetEntryMode(t.Context(), testDB, entryByApp); err != nil {
		t.Fatal(err)
	}
	token := a.signIn(phone, plate)
	first := decode[sessionOut](a.post("/api/v1/sessions/check-in", token, object{"parking_id": 1}))
	again := decode[sessionOut](a.post("/api/v1/sessions/check-in", token, object{"parking_id": 1}))
	equal(t, "second check-in", again.SessionID, first.SessionID)
	equal(t, "state", first.State, stateOpen)
	done := decode[sessionOut](a.post(
		fmt.Sprintf("/api/v1/sessions/%d/check-out", first.SessionID), token, nil))
	equal(t, "state", done.State, statePaid)
	equal(t, "amount", value(done.Amount), any(0))
}

func TestCheckInIsRefusedWhereACameraReadsPlates(t *testing.T) {
	a := start(t)
	a.post("/api/v1/sessions/check-in", a.signIn(phone, plate), object{"parking_id": 1}).want(409)
}

func TestLiveSession(t *testing.T) {
	a := start(t)
	token := a.signIn(phone, plate)
	live := a.listen("/api/v1/me/live", token)
	if s := receive[sessionMessage](live).Session; s != nil {
		t.Fatalf("already has a session: %+v", s)
	}
	a.pass(gate("in", plate, time.Hour+5*time.Second))
	equal(t, "state", receive[sessionMessage](live).Session.State, stateOpen)
	a.pass(gate("out", plate, 0))
	s := receive[sessionMessage](live).Session
	equal(t, "state", s.State, stateAwaitingPayment)
	equal(t, "amount", value(s.Amount), any(500))
	a.post(a.payURL(token, s.SessionID)+"/succeeded", "", nil).want(200)
	equal(t, "state", receive[sessionMessage](live).Session.State, statePaid)
}

func TestLiveSessionNeedsAToken(t *testing.T) {
	start(t).listen("/api/v1/me/live", "wrong").wantClosed(closeUnauthorized)
}
