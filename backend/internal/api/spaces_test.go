package api

import (
	"testing"
	"time"

	"github.com/ansarchik17/smart-parking-mobile-app/backend/internal/rules"
	"github.com/ansarchik17/smart-parking-mobile-app/backend/internal/store"
)

func (a *app) states() statesOut {
	a.t.Helper()
	return decode[statesOut](a.get("/api/v1/parkings/1/states", ""))
}

func (a *app) shown(spaceID int) spaceState {
	a.t.Helper()
	for _, s := range a.states().Spaces {
		if s.SpaceID == spaceID {
			return s
		}
	}
	a.t.Fatalf("no space %d", spaceID)
	return spaceState{}
}

func TestNothingIsFreeBeforeTheFirstObservation(t *testing.T) {
	a := start(t)
	states := a.states()
	if states.Free != nil || states.Occupied != nil || states.UpdatedAt != nil {
		t.Fatalf("got numbers: %+v", states.summary)
	}
	equal(t, "state", a.shown(1).State, rules.Unknown)
}

func TestObservationsReachTheMap(t *testing.T) {
	a := start(t)
	a.see(seen(1, "occupied", 0), seen(2, "free", 0), seen(3, "free", 0))
	states := a.states()
	equal(t, "free", value(states.Free), any(2))
	equal(t, "occupied", value(states.Occupied), any(1))
	equal(t, "state", a.shown(1).State, rules.Occupied)
	equal(t, "source", a.shown(1).Source, rules.Camera)

	parking := decode[[]parkingOut](a.get("/api/v1/parkings", ""))[0]
	equal(t, "free", value(parking.Free), any(2))
	equal(t, "tariff", parking.Tariff, tariffOut{500, 15})
	equal(t, "freshness", parking.FreshnessLimitS, 30)
	equal(t, "spaces", len(decode[[]spaceOut](a.get("/api/v1/parkings/1/layout", ""))), 20)
}

func TestClosureWinsOverTheCamera(t *testing.T) {
	a := start(t)
	a.see(seen(5, "free", 0), seen(6, "free", 0)) // The seed closes A5.
	equal(t, "state", a.shown(5).State, rules.Unavailable)
	equal(t, "reason", value(a.shown(5).Reason), any("Уборка снега"))
	equal(t, "free", value(a.states().Free), any(1))

	a.exec(`UPDATE closure SET closed_at = now()`)
	equal(t, "state", a.shown(5).State, rules.Free)
}

func TestLateDataDoesNotReplaceNewerData(t *testing.T) {
	a := start(t)
	a.see(seen(1, "occupied", 0))
	a.see(seen(1, "free", 10*time.Second))
	equal(t, "state", a.shown(1).State, rules.Occupied)
}

func TestBadItemsAreRejectedWithoutLosingTheRest(t *testing.T) {
	a := start(t)
	result := a.see(seen(1, "free", 0), seen(2, "free", -time.Minute), seen(999, "free", 0))
	equal(t, "result", result, ingestOut{Accepted: 1, Rejected: 2})
	equal(t, "state", a.shown(2).State, rules.Unknown)
}

func TestIngestNeedsTheDeviceToken(t *testing.T) {
	a := start(t)
	body := object{"device_id": store.PilotDeviceID, "observations": []object{seen(1, "free", 0)}}
	a.post("/api/v1/ingest", "", body).want(401)
	a.post("/api/v1/ingest", a.signIn(phone, ""), body).want(401)
}

func TestLiveStates(t *testing.T) {
	a := start(t)
	live := a.listen("/api/v1/parkings/1/live", "")
	first := receive[statesOut](live)
	equal(t, "type", first.Type, "states")
	equal(t, "free", value(first.Free), any("none"))

	// The first sweep may also have sent the initial states.
	a.see(seen(1, "free", 0), seen(2, "occupied", 0))
	message := receive[statesOut](live)
	for message.Free == nil {
		message = receive[statesOut](live)
	}
	equal(t, "free", *message.Free, 1)
	equal(t, "occupied", *message.Occupied, 1)

	// The camera stops: the backend itself reports Unknown within a second.
	a.exec(`UPDATE space_state SET observed_at = $1`, ago(31*time.Second))
	message = receive[statesOut](live)
	equal(t, "free", value(message.Free), any("none"))
	for _, s := range message.Spaces {
		if s.State != rules.Unknown && s.State != rules.Unavailable {
			t.Fatalf("space %d is still %s", s.SpaceID, s.State)
		}
	}
}

func TestRepeatedStateIsSentButNotStoredAgain(t *testing.T) {
	a := start(t)
	live := a.listen("/api/v1/parkings/1/live", "")
	receive[statesOut](live)
	var times []time.Time
	for range 2 {
		a.see(seen(1, "free", 0))
		message := receive[statesOut](live)
		for message.UpdatedAt == nil {
			message = receive[statesOut](live)
		}
		times = append(times, *message.UpdatedAt)
	}
	if !times[0].Before(times[1]) {
		t.Fatalf("not newer: %v", times)
	}
	equal(t, "history", queryOne[int](a,
		`SELECT count(*) FROM state_history WHERE space_id = 1 AND state = 'free'`), 1)
}

func TestUnknownParking(t *testing.T) {
	a := start(t)
	a.get("/api/v1/parkings/2/states", "").want(404)
	a.listen("/api/v1/parkings/2/live", "").wantClosed(closeNotFound)
}
