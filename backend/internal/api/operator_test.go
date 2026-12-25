package api

import (
	"fmt"
	"math"
	"net/http"
	"net/url"
	"strings"
	"testing"
	"time"

	"github.com/ansarchik17/smart-parking-mobile-app/backend/internal/rules"
)

const sessionsURL = "/api/v1/parkings/1/sessions"

func (a *app) audit(token string) []auditOut {
	a.t.Helper()
	return decode[[]auditOut](a.get("/api/v1/audit?parking_id=1", token))
}

func (a *app) problems(token string) []operatorSessionOut {
	a.t.Helper()
	return decode[[]operatorSessionOut](a.get(sessionsURL+"?problems=true", token))
}

// oneProblem fails unless exactly one session needs the operator.
func (a *app) oneProblem(token, problem string) operatorSessionOut {
	a.t.Helper()
	list := a.problems(token)
	equal(a.t, "problems", len(list), 1)
	equal(a.t, "problem", value(list[0].Problem), any(problem))
	return list[0]
}

func (a *app) barrier(token string) []barrierEventOut {
	a.t.Helper()
	return decode[[]barrierEventOut](a.get("/api/v1/parkings/1/barrier", token))
}

func (a *app) resolve(token string, id int, action, plate, reason string) answer {
	a.t.Helper()
	body := object{"action": action, "reason": reason}
	if plate != "" {
		body["plate"] = plate
	}
	return a.post(fmt.Sprintf("/api/v1/sessions/%d/resolve", id), token, body)
}

// Access

func TestLoginAndLogout(t *testing.T) {
	a := start(t)
	operator := a.operator()
	other := a.logIn()
	a.get(sessionsURL, operator).want(200)
	a.post("/api/v1/auth/logout", operator, nil).want(204)
	a.get(sessionsURL, operator).want(401)
	a.get(sessionsURL, other).want(200) // The other login goes on.
}

func TestSessionEndsAfter15IdleMinutes(t *testing.T) {
	a := start(t)
	operator := a.operator()
	a.exec(`UPDATE user_token SET last_used_at = $1`, ago(14*time.Minute))
	a.get(sessionsURL, operator).want(200)
	// That request counted as activity.
	if used := queryOne[time.Time](a, `SELECT last_used_at FROM user_token`); used.Before(ago(time.Minute)) {
		t.Fatalf("last used at %v", used)
	}
	a.exec(`UPDATE user_token SET last_used_at = $1`, ago(15*time.Minute+time.Second))
	a.get(sessionsURL, operator).want(401)
}

func TestFiveWrongPasswordsLockTheLogin(t *testing.T) {
	a := start(t)
	a.operator()
	attempt := func(login, password string) int {
		return a.post("/api/v1/auth/login", "", object{"login": login, "password": password}).Status
	}
	equal(t, "unknown login", attempt("nobody", "wrong"), 401)
	for range 5 {
		equal(t, "wrong password", attempt(operatorLogin, "wrong"), 401)
	}
	equal(t, "locked", attempt(operatorLogin, operatorPassword), 429)
	a.exec(`UPDATE user_account SET locked_until = $1`, ago(time.Second))
	equal(t, "after the lock", attempt(operatorLogin, operatorPassword), 200)
}

func TestOperatorWithoutTheParkingSeesAndChangesNothing(t *testing.T) {
	a := start(t)
	operator := a.operator()
	a.see(seen(1, "free", 0))
	a.pass(gate("in", "", 0))
	a.exec(`DELETE FROM user_parking`)
	id := queryOne[int](a, `SELECT id FROM parking_session`)
	for _, path := range []string{
		"/parkings/1/closures", "/parkings/1/corrections", "/parkings/1/sessions",
		"/parkings/1/barrier", "/audit?parking_id=1",
		"/reports/quality?parking_id=1&from=2026-01-01T00:00:00Z&to=2027-01-01T00:00:00Z",
	} {
		a.get("/api/v1"+path, operator).want(403)
	}
	a.post("/api/v1/closures", operator, object{"parking_id": 1, "reason": "x"}).want(403)
	a.call(http.MethodDelete, "/api/v1/closures/1", operator, nil).want(403)
	a.post("/api/v1/corrections", operator,
		object{"space_id": 1, "state": "free", "reason": "x"}).want(403)
	a.call(http.MethodPut, "/api/v1/parkings/1/tariff", operator,
		object{"price_per_hour": 1, "grace_minutes": 1, "reason": "x"}).want(403)
	a.resolve(operator, id, "close", "", "x").want(403)
	a.listen("/api/v1/parkings/1/operator-live", operator).wantClosed(closeForbidden)
}

func TestADriverIsNotAnOperator(t *testing.T) {
	a := start(t)
	driver := a.signIn(phone, "")
	a.get(sessionsURL, driver).want(401)
	a.listen("/api/v1/parkings/1/operator-live", driver).wantClosed(closeUnauthorized)
}

// Spaces

func TestCloseAndOpenSpaces(t *testing.T) {
	a := start(t)
	operator := a.operator()
	a.see(seen(3, "free", 0), seen(4, "free", 0))
	body := object{"parking_id": 1, "space_ids": []int{3, 4}, "reason": " снег "}
	closures := decode[[]closureOut](a.post("/api/v1/closures", operator, body).want(201))
	equal(t, "closures", len(closures), 2)
	equal(t, "state", a.shown(3).State, rules.Unavailable)
	equal(t, "reason", value(a.shown(3).Reason), any("снег"))
	a.post("/api/v1/closures", operator, body).want(409)
	a.post("/api/v1/closures", operator,
		object{"parking_id": 1, "space_ids": []int{999}, "reason": "x"}).want(404)

	path := fmt.Sprintf("/api/v1/closures/%d", closures[0].ID)
	a.call(http.MethodDelete, path, operator, nil).want(204)
	a.call(http.MethodDelete, path, operator, nil).want(409)
	equal(t, "state", a.shown(3).State, rules.Free)
	var actions []string
	for _, entry := range a.audit(operator) {
		actions = append(actions, entry.Action)
	}
	equalList(t, "log", actions, "open_space", "close_space", "close_space")
}

func TestCloseTheWholeParking(t *testing.T) {
	a := start(t)
	operator := a.operator()
	// A5 is closed by the seed already.
	closed := decode[[]closureOut](a.post("/api/v1/closures", operator,
		object{"parking_id": 1, "reason": "ремонт"}))
	equal(t, "closed now", len(closed), 19)
	all := decode[[]closureOut](a.get("/api/v1/parkings/1/closures", operator))
	equal(t, "closed", len(all), 20)
}

func TestReasonIsRequired(t *testing.T) {
	a := start(t)
	operator := a.operator()
	a.post("/api/v1/closures", operator,
		object{"parking_id": 1, "space_ids": []int{3}, "reason": "  "}).want(422)
	a.post("/api/v1/corrections", operator,
		object{"space_id": 3, "state": "free", "reason": ""}).want(422)
	a.post("/api/v1/corrections", operator,
		object{"space_id": 3, "state": "free", "reason": strings.Repeat("я", 301)}).want(422)
	equal(t, "log", len(a.audit(operator)), 0)
}

func TestCorrectionOverridesTheCameraUntilItEnds(t *testing.T) {
	a := start(t)
	operator := a.operator()
	a.see(seen(1, "occupied", 0))
	correct := func() correctionOut {
		return decode[correctionOut](a.post("/api/v1/corrections", operator,
			object{"space_id": 1, "state": "free", "reason": "место пустое"}).want(201))
	}
	correction := correct()
	equal(t, "detected", correction.Detected, rules.Occupied)
	a.see(seen(1, "occupied", 0))
	equal(t, "state", a.shown(1).State, rules.Free)
	equal(t, "source", a.shown(1).Source, rules.Operator)
	entry := a.audit(operator)[0]
	equal(t, "login", entry.Login, operatorLogin)
	equal(t, "before", entry.Before["detected"], any("occupied"))
	equal(t, "after", entry.After["corrected"], any("free"))
	equal(t, "reason", value(entry.Reason), any("место пустое"))

	path := fmt.Sprintf("/api/v1/corrections/%d", correction.ID)
	a.call(http.MethodDelete, path, operator, nil).want(204)
	a.call(http.MethodDelete, path, operator, nil).want(409)
	equal(t, "state", a.shown(1).State, rules.Occupied)

	correct()
	a.exec(`UPDATE correction SET expires_at = $1`, ago(time.Second))
	equal(t, "state", a.shown(1).State, rules.Occupied)
	list := decode[[]correctionOut](a.get("/api/v1/parkings/1/corrections", operator))
	equal(t, "corrections", len(list), 0)
}

// Sessions

func TestPlateEnteredAtTheEntry(t *testing.T) {
	a := start(t)
	operator, driver := a.operator(), a.signIn(phone, plate)
	a.pass(gate("in", "", 61*time.Minute))
	problem := a.oneProblem(operator, "plate_not_recognized")
	fixed := decode[operatorSessionOut](
		a.resolve(operator, problem.SessionID, "enter_plate", "777 aba 01", "x"))
	equal(t, "state", fixed.State, stateOpen)
	equal(t, "problem", value(fixed.Problem), any("none"))
	// The driver sees the session with the real entry time and leaves as usual.
	equal(t, "state", a.current(driver).State, stateOpen)
	a.pass(gate("out", plate, 0))
	equal(t, "amount", value(a.current(driver).Amount), any(500))
}

func TestPlateEnteredAtTheExit(t *testing.T) {
	a := start(t)
	operator, driver := a.operator(), a.signIn(phone, plate)
	a.pass(gate("in", plate, 130*time.Minute+5*time.Second), gate("out", "", 0))
	id := a.oneProblem(operator, "plate_not_recognized").SessionID
	a.resolve(operator, id, "enter_plate", otherPlate, "x").want(409)
	fixed := decode[operatorSessionOut](a.resolve(operator, id, "enter_plate", plate, "x"))
	equal(t, "state", fixed.State, stateAwaitingPayment)
	equal(t, "amount", value(fixed.Amount), any(1000))
	equal(t, "state", a.current(driver).State, stateAwaitingPayment)
	equal(t, "problems", len(a.problems(operator)), 0)
}

func TestOperatorLetsTheCarOutWithoutPayment(t *testing.T) {
	a := start(t)
	operator := a.operator()
	driver, id := a.due()
	a.post(a.payURL(driver, id)+"/declined", "", nil).want(200)
	a.oneProblem(operator, "payment_failed")
	equal(t, "barrier", len(a.barrier(operator)), 0)

	pay := a.payURL(driver, id)
	paid := decode[operatorSessionOut](a.resolve(operator, id, "allow_exit", "", "x"))
	equal(t, "state", paid.State, statePaid)
	equal(t, "reason", a.barrier(operator)[0].Reason, barrierOperator)
	// The driver cannot be charged any more.
	wantText(t, a.post(pay+"/succeeded", "", nil), "Платёж отменён")
	equal(t, "barrier", len(a.barrier(operator)), 1)
	entry := a.audit(operator)[0]
	equal(t, "action", entry.Action, "allow_exit")
	equal(t, "before", entry.Before["state"], any(statePaymentFailed))
	equal(t, "after", entry.After["state"], any(statePaid))
}

func TestCarWithoutExitCanBeClosed(t *testing.T) {
	a := start(t)
	operator, driver := a.operator(), a.signIn(phone, plate)
	a.pass(gate("in", plate, 25*time.Hour))
	id := a.oneProblem(operator, "no_exit").SessionID
	a.resolve(operator, id, "allow_exit", "", "x").want(409)
	a.resolve(operator, id, "close", "", " ").want(422)
	closed := decode[operatorSessionOut](a.resolve(operator, id, "close", "", "x"))
	equal(t, "state", closed.State, stateClosed)
	a.resolve(operator, id, "close", "", "x").want(409)
	if s := a.current(driver); s != nil {
		t.Fatalf("still has a session: %+v", s)
	}
	equal(t, "history", len(decode[[]sessionOut](a.get("/api/v1/me/sessions", driver))), 0)
	equal(t, "barrier", len(a.barrier(operator)), 0)
	list := decode[[]operatorSessionOut](a.get(sessionsURL+"?state=closed&state=paid", operator))
	equal(t, "closed sessions", len(list), 1)
	a.get(sessionsURL+"?state=wrong", operator).want(422)
}

func TestOperatorLiveShowsSessionsAndTheBarrier(t *testing.T) {
	a := start(t)
	operator, driver := a.operator(), a.signIn(phone, plate)
	live := a.listen("/api/v1/parkings/1/operator-live", operator)
	equal(t, "sessions", len(receive[operatorMessage](live).Sessions), 0)
	a.pass(gate("in", plate, time.Hour), gate("out", plate, 0))
	s := receive[operatorMessage](live).Sessions[0]
	equal(t, "state", s.State, stateAwaitingPayment)
	a.post(a.payURL(driver, s.SessionID)+"/succeeded", "", nil).want(200)
	equal(t, "sessions", len(receive[operatorMessage](live).Sessions), 0)
	opened := receive[barrierMessage](live)
	equal(t, "type", opened.Type, "barrier")
	equal(t, "session", opened.SessionID, s.SessionID)
	equal(t, "plate", value(opened.Plate), any(plate))
	equal(t, "barrier", opened.State, "open")
}

func TestOperatorLiveClosesWithTheSession(t *testing.T) {
	a := start(t)
	live := a.listen("/api/v1/parkings/1/operator-live", a.operator())
	receive[operatorMessage](live)
	a.exec(`UPDATE user_token SET last_used_at = $1`, ago(16*time.Minute))
	live.wantClosed(closeUnauthorized)
}

// Tariff, log and report

func TestNewTariffIsOnlyForNewSessions(t *testing.T) {
	a := start(t)
	operator := a.operator()
	a.pass(gate("in", plate, time.Hour))
	set := func(price, grace int) answer {
		return a.call(http.MethodPut, "/api/v1/parkings/1/tariff", operator, object{
			"price_per_hour": price, "grace_minutes": grace, "reason": "новый договор",
		})
	}
	set(700, 60).want(422)
	set(-1, 10).want(422)
	set(700, 10).want(200)
	parking := decode[[]parkingOut](a.get("/api/v1/parkings", ""))[0]
	equal(t, "tariff", parking.Tariff, tariffOut{700, 10})
	a.pass(gate("out", plate, 0), gate("in", otherPlate, 0))
	list := decode[[]operatorSessionOut](a.get(sessionsURL, operator))
	equal(t, "sessions", len(list), 2)
	equal(t, "new session", list[0].Tariff.PricePerHour, 700)
	equal(t, "old session", list[1].Tariff.PricePerHour, 500)
}

func TestAuditLogCannotBeChanged(t *testing.T) {
	a := start(t)
	operator := a.operator()
	a.post("/api/v1/closures", operator, object{"parking_id": 1, "reason": "снег"}).want(201)
	for _, sql := range []string{`UPDATE audit_log SET reason = 'другое'`, `DELETE FROM audit_log`} {
		_, err := testDB.Exec(t.Context(), sql)
		if err == nil || !strings.Contains(err.Error(), "append-only") {
			t.Errorf("%s: %v", sql, err)
		}
	}
}

func TestAuditPages(t *testing.T) {
	a := start(t)
	operator := a.operator()
	a.post("/api/v1/closures", operator, object{"parking_id": 1, "reason": "снег"}).want(201)
	page := func(query string) answer { return a.get("/api/v1/audit?parking_id=1&"+query, operator) }
	first := decode[[]auditOut](page("limit=10"))
	second := decode[[]auditOut](page(fmt.Sprint("limit=10&before_id=", first[9].ID)))
	equal(t, "first page", len(first), 10)
	equal(t, "second page", len(second), 9)
	equal(t, "next id", second[0].ID, first[9].ID-1)
	page("limit=0").want(422)
	page("limit=201").want(422)
}

func TestQualityReport(t *testing.T) {
	a := start(t)
	operator := a.operator()
	begin := ago(time.Hour)
	report := func(from, to time.Time) answer {
		return a.get("/api/v1/reports/quality?"+url.Values{
			"parking_id": {"1"},
			"from":       {from.Format(time.RFC3339Nano)}, "to": {to.Format(time.RFC3339Nano)},
		}.Encode(), operator)
	}
	share := func(r qualityReport, want float64) {
		t.Helper()
		if r.UnknownShare == nil || math.Abs(*r.UnknownShare-want) > 0.01 {
			t.Fatalf("unknown share %v, want %v", value(r.UnknownShare), want)
		}
	}
	// One space: 10 min free, 30 min unknown, 20 min occupied. The first sweep
	// writes all spaces, so wait for it and then replace the history.
	for queryOne[int](a, `SELECT count(*) FROM state_history`) == 0 {
		time.Sleep(10 * time.Millisecond)
	}
	a.exec(`DELETE FROM state_history`)
	for _, row := range []struct {
		minutes int
		state   string
	}{{0, "free"}, {10, "unknown"}, {40, "occupied"}} {
		a.exec(`INSERT INTO state_history (space_id, state, source, started_at)
			VALUES (1, $1, 'camera', $2)`,
			row.state, begin.Add(time.Duration(row.minutes)*time.Minute))
	}
	a.pass(gate("in", plate, 5*time.Minute), gate("in", "", 4*time.Minute))
	a.post("/api/v1/corrections", operator,
		object{"space_id": 2, "state": "free", "reason": "x"}).want(201)

	full := decode[qualityReport](report(begin, begin.Add(59*time.Minute)))
	share(full, 30.0/59)
	equal(t, "gate reads", full.GateReads, 2)
	equal(t, "failed gate reads", full.FailedGateReads, 1)
	// A period that starts and ends inside states.
	share(decode[qualityReport](report(begin.Add(5*time.Minute), begin.Add(20*time.Minute))), 10.0/15)
	equal(t, "corrections", decode[qualityReport](report(begin, ago(-time.Minute))).Corrections, 1)
	empty := decode[qualityReport](report(begin.AddDate(0, 0, -2), begin.AddDate(0, 0, -1)))
	equal(t, "share without data", value(empty.UnknownShare), any("none"))
	report(begin, begin).want(422)
}
