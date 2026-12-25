package api

import (
	_ "embed"
	"net/http"
)

//go:embed openapi.json
var openAPIFile []byte

//go:embed docs.html
var docsFile []byte

func openAPI(w http.ResponseWriter, _ *http.Request) error {
	w.Header().Set("Content-Type", "application/json")
	_, _ = w.Write(openAPIFile)
	return nil
}

func docsPage(w http.ResponseWriter, _ *http.Request) error {
	w.Header().Set("Content-Type", "text/html; charset=utf-8")
	_, _ = w.Write(docsFile)
	return nil
}
