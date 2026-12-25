// Package rules holds the pure rules from the requirements. It does not use
// the database, so the rules are easy to test.
package rules

import (
	"regexp"
	"strings"
	"time"
	"unicode"
)

// Status is what a driver sees for a space.
type Status string

const (
	Free        Status = "free"
	Occupied    Status = "occupied"
	Unavailable Status = "unavailable"
	Unknown     Status = "unknown"
)

// Source says who set the state.
type Source string

const (
	Camera   Source = "camera"
	Operator Source = "operator"
	System   Source = "system"
)

// Known is everything known about a space at some moment. Nil means nothing.
type Known struct {
	ClosureReason  *string
	Corrected      *Status
	Detected       *Status
	DetectedReason *string
	ObservedAt     *time.Time
}

// Displayed is what the apps show for a space (architecture, section 6.1).
type Displayed struct {
	Status Status
	Source Source
	// Reason is the operator's text for a closure or a code such as "stale".
	Reason *string
}

// Display applies the precedence: closure, correction, fresh detection, unknown (AD-4).
func Display(k Known, now time.Time, limit time.Duration) Displayed {
	switch {
	case k.ClosureReason != nil:
		return Displayed{Unavailable, Operator, k.ClosureReason}
	case k.Corrected != nil:
		return Displayed{*k.Corrected, Operator, nil}
	case k.Detected == nil || Stale(k.ObservedAt, now, limit):
		stale := "stale"
		return Displayed{Unknown, System, &stale}
	default:
		return Displayed{*k.Detected, Camera, k.DetectedReason}
	}
}

// Stale reports whether data is missing or older than the limit.
func Stale(at *time.Time, now time.Time, limit time.Duration) bool {
	return at == nil || now.Sub(*at) > limit
}

// Minutes is the parking time in full minutes.
func Minutes(entry, exit time.Time) int {
	return max(0, int(exit.Sub(entry)/time.Minute))
}

// Amount follows section 3.5 of the requirements: 2 h 10 min at 500 per hour is 1000.
func Amount(minutes, pricePerHour, graceMinutes int) int {
	hours := minutes / 60
	if minutes%60 > graceMinutes {
		hours++
	}
	return hours * pricePerHour
}

var (
	platePattern = regexp.MustCompile(`^[0-9]{3}[A-Z]{2,3}[0-9]{2}$`)
	lookalikes   = strings.NewReplacer(
		"А", "A", "В", "B", "С", "C", "Е", "E", "Н", "H", "К", "K",
		"М", "M", "О", "O", "Р", "P", "Т", "T", "Х", "X", "У", "Y",
	)
)

// NormalizePlate returns a plate like 777ABA01. It is false for a text that is
// not a Kazakhstani plate. Cyrillic letters that look like Latin ones are replaced.
func NormalizePlate(text string) (string, bool) {
	plate := strings.Map(func(r rune) rune {
		if r == '-' || unicode.IsSpace(r) {
			return -1
		}
		return r
	}, strings.ToUpper(text))
	plate = lookalikes.Replace(plate)
	return plate, platePattern.MatchString(plate)
}

// NormalizePhone returns +7XXXXXXXXXX. It is false for a number that is not Kazakhstani.
func NormalizePhone(text string) (string, bool) {
	digits := strings.Map(func(r rune) rune {
		if r >= '0' && r <= '9' {
			return r
		}
		return -1
	}, text)
	if len(digits) == 11 && (digits[0] == '7' || digits[0] == '8') {
		digits = digits[1:]
	}
	if len(digits) != 10 || digits[0] != '7' {
		return "", false
	}
	return "+7" + digits, true
}
