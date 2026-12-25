package api

import (
	"encoding/json"
	"slices"
	"strings"
	"testing"
)

// The description is written by hand, so check that no method is missing.
func TestDescriptionListsEveryMethod(t *testing.T) {
	var document struct {
		Paths map[string]map[string]any
	}
	if err := json.Unmarshal(openAPIFile, &document); err != nil {
		t.Fatal(err)
	}
	var described, served []string
	for path, methods := range document.Paths {
		for method := range methods {
			described = append(described, strings.ToUpper(method)+" "+path)
		}
	}
	for _, r := range New(nil, Config{}).routes() {
		// OpenAPI cannot describe WebSocket. They are listed in the introduction.
		if strings.Contains(r.pattern, "/api/") && !strings.HasSuffix(r.pattern, "live") {
			served = append(served, r.pattern)
		}
	}
	slices.Sort(described)
	slices.Sort(served)
	equalList(t, "methods", described, served...)
}

func TestDocsAndBrowserAccess(t *testing.T) {
	a := start(t)
	wantText(t, a.get("/docs", "").want(200), "swagger-ui")
	a.get("/openapi.json", "").want(200)
	a.get("/health", "").want(200)
	a.call("OPTIONS", "/api/v1/me", "", nil).want(204)
}
