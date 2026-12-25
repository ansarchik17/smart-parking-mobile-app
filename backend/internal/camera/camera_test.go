package camera

import (
	"context"
	"encoding/json"
	"io"
	"net/http"
	"net/http/httptest"
	"strings"
	"testing"
)

type sent struct {
	Observations []struct {
		SpaceID int `json:"space_id"`
		State   string
	}
	GateEvents []struct {
		Direction  string
		PlateText  *string `json:"plate_text"`
		Recognized bool
	} `json:"gate_events"`
}

func TestCommands(t *testing.T) {
	var last *sent
	server := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		if r.Method == http.MethodGet {
			_, _ = io.WriteString(w, `[{"id": 1, "label": "A1"}, {"id": 2, "label": "A2"}, {"id": 10, "label": "A10"}]`)
			return
		}
		if r.Header.Get("Authorization") != "Bearer token" {
			t.Error("no device token")
		}
		last = &sent{}
		if err := json.NewDecoder(r.Body).Decode(last); err != nil {
			t.Error(err)
		}
	}))
	defer server.Close()
	ctx := t.Context()
	cam, err := New(ctx, server.URL, "token", 1, "edge-01")
	if err != nil {
		t.Fatal(err)
	}
	for _, step := range []struct{ command, want string }{
		{"occupy a2", "occupied occupied unknown"},
		{"free A1", "free occupied unknown"},
		{"free A99", "unknown command"},
		{"full", "occupied occupied unknown"},
		{"offline", "nothing"},
		{"free A1", "nothing"},
		{"online", "free occupied unknown"},
		{"in 777ABA01 130", "in 777ABA01"},
		{"in 777ABA01 soon", "unknown command"},
		{"in ?", "in not recognized"},
		{"out 777ABA01", "out 777ABA01"},
		{"dance", "unknown command"},
	} {
		last = nil
		known, err := cam.execute(ctx, strings.Fields(step.command))
		if err != nil {
			t.Fatal(err)
		}
		got := describe(last)
		if !known {
			got = "unknown command"
		}
		if got != step.want {
			t.Errorf("%s: sent %q, want %q", step.command, got, step.want)
		}
	}
}

func describe(data *sent) string {
	var words []string
	switch {
	case data == nil:
		return "nothing"
	case len(data.GateEvents) == 1 && data.GateEvents[0].Recognized:
		return data.GateEvents[0].Direction + " " + *data.GateEvents[0].PlateText
	case len(data.GateEvents) == 1:
		return data.GateEvents[0].Direction + " not recognized"
	}
	for _, o := range data.Observations {
		words = append(words, o.State)
	}
	return strings.Join(words, " ")
}

func TestQuitStopsTheCamera(t *testing.T) {
	server := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, _ *http.Request) {
		_, _ = io.WriteString(w, "[]")
	}))
	defer server.Close()
	cam, err := New(t.Context(), server.URL, "token", 1, "edge-01")
	if err != nil {
		t.Fatal(err)
	}
	if err := cam.Run(context.Background(), strings.NewReader("quit\n"), io.Discard, true); err != nil {
		t.Fatal(err)
	}
}
