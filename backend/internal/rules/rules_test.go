package rules

import (
	"testing"
	"time"
)

func TestAmount(t *testing.T) {
	for minutes, want := range map[int]int{
		0: 0, 10: 0, 15: 0, 16: 500, 75: 500, 76: 1000, 130: 1000, 136: 1500,
	} {
		if got := Amount(minutes, 500, 15); got != want {
			t.Errorf("Amount(%d) = %d, want %d", minutes, got, want)
		}
	}
}

func TestMinutes(t *testing.T) {
	entry := time.Date(2026, 12, 24, 12, 0, 0, 0, time.UTC)
	if got := Minutes(entry, entry.Add(2*time.Hour+10*time.Minute+59*time.Second)); got != 130 {
		t.Errorf("got %d, want 130", got)
	}
	if got := Minutes(entry, entry.Add(-time.Hour)); got != 0 {
		t.Errorf("exit before entry: got %d, want 0", got)
	}
}

func TestDisplay(t *testing.T) {
	now := time.Date(2026, 12, 24, 12, 0, 0, 0, time.UTC)
	free, occupied, snow := Free, Occupied, "snow"
	seen := func(age time.Duration) Known {
		at := now.Add(-age)
		return Known{Detected: &free, ObservedAt: &at}
	}
	with := func(k Known, closure *string, corrected *Status) Known {
		k.ClosureReason, k.Corrected = closure, corrected
		return k
	}
	for name, c := range map[string]struct {
		known  Known
		status Status
		source Source
		reason string
	}{
		"fresh":                    {seen(5 * time.Second), Free, Camera, ""},
		"exactly at the limit":     {seen(30 * time.Second), Free, Camera, ""},
		"stale":                    {seen(31 * time.Second), Unknown, System, "stale"},
		"never seen":               {Known{}, Unknown, System, "stale"},
		"correction over camera":   {with(seen(5*time.Second), nil, &occupied), Occupied, Operator, ""},
		"correction of stale data": {with(seen(time.Minute), nil, &occupied), Occupied, Operator, ""},
		"closure over everything":  {with(seen(5*time.Second), &snow, &occupied), Unavailable, Operator, "snow"},
		"closure of stale data":    {with(seen(time.Minute), &snow, nil), Unavailable, Operator, "snow"},
	} {
		t.Run(name, func(t *testing.T) {
			got := Display(c.known, now, 30*time.Second)
			reason := ""
			if got.Reason != nil {
				reason = *got.Reason
			}
			if got.Status != c.status || got.Source != c.source || reason != c.reason {
				t.Errorf("got %s %s %q, want %s %s %q",
					got.Status, got.Source, reason, c.status, c.source, c.reason)
			}
		})
	}
}

func TestNormalizePlate(t *testing.T) {
	for text, want := range map[string]string{
		"777 aba 01": "777ABA01",
		"777АВА01":   "777ABA01", // Cyrillic letters.
		"777AB01":    "777AB01",
		"ABC":        "",
		"":           "",
	} {
		got, ok := NormalizePlate(text)
		if ok != (want != "") || ok && got != want {
			t.Errorf("NormalizePlate(%q) = %q, %v, want %q", text, got, ok, want)
		}
	}
}

func TestNormalizePhone(t *testing.T) {
	for text, want := range map[string]string{
		"8 701 123-45-67":  "+77011234567",
		"+7 701 123 45 67": "+77011234567",
		"701 123":          "",
		"+7 912 123 45 67": "",
	} {
		if got, ok := NormalizePhone(text); got != want || ok != (want != "") {
			t.Errorf("NormalizePhone(%q) = %q, %v, want %q", text, got, ok, want)
		}
	}
}
