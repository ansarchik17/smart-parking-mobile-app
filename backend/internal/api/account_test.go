package api

import (
	"testing"
	"time"
)

func (a *app) verify(code string) int {
	a.t.Helper()
	return a.post("/api/v1/auth/sms/verify", "",
		object{"phone": phone, "code": code, "consent": true}).Status
}

func (a *app) requestCode() int {
	a.t.Helper()
	return a.post("/api/v1/auth/sms", "", object{"phone": phone}).Status
}

func TestSignInAndOut(t *testing.T) {
	a := start(t)
	token := a.signIn(phone, plate)
	me := decode[object](a.get("/api/v1/me", token))
	equal(t, "phone", me["phone"], any(phone))
	equal(t, "plate", me["plate"], any(plate))
	a.post("/api/v1/auth/sign-out", token, nil).want(204)
	a.get("/api/v1/me", token).want(401)
}

func TestCodeWorksOnceAndNeedsConsent(t *testing.T) {
	a := start(t)
	a.requestCode()
	a.post("/api/v1/auth/sms/verify", "",
		object{"phone": phone, "code": "1234", "consent": false}).want(422)
	equal(t, "first", a.verify("1234"), 200)
	equal(t, "second", a.verify("1234"), 400)
}

func TestExpiredCode(t *testing.T) {
	a := start(t)
	a.requestCode()
	a.exec(`UPDATE sms_code SET expires_at = $1`, ago(time.Second))
	equal(t, "status", a.verify("1234"), 400)
}

func TestThreeWrongCodesLockThePhone(t *testing.T) {
	a := start(t)
	a.requestCode()
	equalList(t, "wrong", []int{a.verify("0000"), a.verify("0000")}, 400, 400)
	// A new code does not give new guesses.
	a.exec(`UPDATE sms_code SET sent_at = $1`, ago(time.Minute))
	equal(t, "new code", a.requestCode(), 204)
	equal(t, "third wrong", a.verify("0000"), 400)
	equal(t, "locked", a.verify("1234"), 429)
	equal(t, "no code while locked", a.requestCode(), 429)

	a.exec(`UPDATE sms_code SET locked_until = $1`, ago(time.Second))
	a.requestCode()
	equal(t, "after the lock", a.verify("1234"), 200)
}

func TestCodesAreNotSentTooOften(t *testing.T) {
	a := start(t)
	equalList(t, "statuses", []int{a.requestCode(), a.requestCode()}, 204, 429)
}

func TestPlateBelongsToOneDriver(t *testing.T) {
	a := start(t)
	a.signIn(phone, plate)
	other := a.signIn(otherPhone, "")
	a.post("/api/v1/me/vehicles", other, object{"plate": "777 ABA 01"}).want(409)
	equal(t, "plate", decode[object](a.get("/api/v1/me", other))["plate"], nil)
}

func TestPlateAddedAfterEntryLinksTheSession(t *testing.T) {
	a := start(t)
	a.pass(gate("in", plate, 20*time.Minute))
	token := a.signIn(phone, plate)
	equal(t, "state", a.current(token).State, stateOpen)
	// The plate cannot change and the driver cannot leave while the car is inside.
	a.post("/api/v1/me/vehicles", token, object{"plate": otherPlate}).want(409)
	a.post("/api/v1/auth/sign-out", token, nil).want(409)
}
