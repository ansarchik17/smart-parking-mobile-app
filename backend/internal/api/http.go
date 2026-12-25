package api

import (
	"encoding/json"
	"errors"
	"log/slog"
	"net/http"
	"strconv"
	"strings"

	"github.com/jackc/pgx/v5"
	"github.com/jackc/pgx/v5/pgconn"
)

const maxBody = 2 << 20

// apiError is an answer that the person can read. The app shows Detail as is.
type apiError struct {
	Status int    `json:"-"`
	Detail string `json:"detail"`
}

func (e *apiError) Error() string { return e.Detail }

func fail(status int, detail string) error { return &apiError{status, detail} }

var (
	errBadRequest = fail(http.StatusUnprocessableEntity, "Проверьте данные запроса.")
	errNoParking  = fail(http.StatusNotFound, "Парковка не найдена.")
	errNoSession  = fail(http.StatusNotFound, "Сессия не найдена.")
)

// handler turns a returned error into a JSON answer.
type handler func(w http.ResponseWriter, r *http.Request) error

func (h handler) ServeHTTP(w http.ResponseWriter, r *http.Request) {
	err := h(w, r)
	if err == nil {
		return
	}
	var known *apiError
	if !errors.As(err, &known) {
		if r.Context().Err() != nil {
			return // The client has left.
		}
		slog.Error("request failed", "method", r.Method, "path", r.URL.Path, "error", err)
		known = &apiError{http.StatusInternalServerError, "Ошибка на сервере. Попробуйте ещё раз."}
	}
	_ = reply(w, known.Status, known)
}

func reply(w http.ResponseWriter, status int, body any) error {
	data, err := json.Marshal(body)
	if err != nil {
		return err
	}
	w.Header().Set("Content-Type", "application/json; charset=utf-8")
	w.WriteHeader(status)
	_, _ = w.Write(data) // An error here means that the client has left.
	return nil
}

func noContent(w http.ResponseWriter) error {
	w.WriteHeader(http.StatusNoContent)
	return nil
}

// read parses a JSON body and checks it.
func read[T interface{ valid() bool }](w http.ResponseWriter, r *http.Request) (T, error) {
	var body T
	err := json.NewDecoder(http.MaxBytesReader(w, r.Body, maxBody)).Decode(&body)
	if err != nil || !body.valid() {
		return body, errBadRequest
	}
	return body, nil
}

func pathID(r *http.Request) (int, error) {
	id, err := strconv.ParseInt(r.PathValue("id"), 10, 32)
	if err != nil {
		return 0, errBadRequest
	}
	return int(id), nil
}

func bearer(r *http.Request) string {
	scheme, token, _ := strings.Cut(r.Header.Get("Authorization"), " ")
	if !strings.EqualFold(scheme, "bearer") {
		return ""
	}
	return token
}

// orNil makes a missing row a nil pointer instead of an error.
func orNil[T any](value *T, err error) (*T, error) {
	if errors.Is(err, pgx.ErrNoRows) {
		return nil, nil
	}
	if err != nil {
		return nil, err
	}
	return value, nil
}

func isUniqueViolation(err error) bool {
	var pgErr *pgconn.PgError
	return errors.As(err, &pgErr) && pgErr.Code == "23505"
}
