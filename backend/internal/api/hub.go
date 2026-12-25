package api

import (
	"context"
	"encoding/json"
	"fmt"
	"log/slog"
	"net/http"
	"sync"
	"time"

	"github.com/coder/websocket"
)

const (
	closeOverloaded   = websocket.StatusTryAgainLater
	closeUnauthorized = websocket.StatusCode(4401)
	closeForbidden    = websocket.StatusCode(4403)
	closeNotFound     = websocket.StatusCode(4404)

	pingEvery = 20 * time.Second
	ioTimeout = 10 * time.Second
)

func parkingTopic(id int) string   { return fmt.Sprint("parking ", id) }
func driverTopic(id int) string    { return fmt.Sprint("driver ", id) }
func operatorsTopic(id int) string { return fmt.Sprint("operators ", id) }

// subscriber is one open live channel.
type subscriber struct {
	messages chan []byte
	closed   chan struct{}
	once     sync.Once
	code     websocket.StatusCode
}

func (s *subscriber) close(code websocket.StatusCode) {
	s.once.Do(func() {
		s.code = code
		close(s.closed)
	})
}

type hub struct {
	mu     sync.Mutex
	topics map[string]map[*subscriber]struct{}
}

func newHub() *hub { return &hub{topics: map[string]map[*subscriber]struct{}{}} }

func (h *hub) subscribe(topic string) *subscriber {
	sub := &subscriber{messages: make(chan []byte, 50), closed: make(chan struct{})}
	h.mu.Lock()
	defer h.mu.Unlock()
	if h.topics[topic] == nil {
		h.topics[topic] = map[*subscriber]struct{}{}
	}
	h.topics[topic][sub] = struct{}{}
	return sub
}

func (h *hub) unsubscribe(topic string, sub *subscriber) {
	h.mu.Lock()
	defer h.mu.Unlock()
	delete(h.topics[topic], sub)
	if len(h.topics[topic]) == 0 {
		delete(h.topics, topic)
	}
}

func (h *hub) hasSubscribers(topic string) bool {
	h.mu.Lock()
	defer h.mu.Unlock()
	return len(h.topics[topic]) > 0
}

func (h *hub) publish(topic string, message any) {
	data, err := json.Marshal(message)
	if err != nil {
		slog.Error("message not sent", "topic", topic, "error", err)
		return
	}
	h.mu.Lock()
	defer h.mu.Unlock()
	for sub := range h.topics[topic] {
		select {
		case sub.messages <- data:
		default:
			// The phone does not read. Drop the connection: after it
			// reconnects it gets a new snapshot.
			sub.close(closeOverloaded)
		}
	}
}

func accept(w http.ResponseWriter, r *http.Request) (*websocket.Conn, error) {
	// Any site may connect: private channels ask for a token, not a cookie.
	return websocket.Accept(w, r, &websocket.AcceptOptions{InsecureSkipVerify: true})
}

// receiveToken reads the first message of a private channel: {"token": "..."}.
// Browsers cannot set headers here, and tokens in the address end up in logs.
func receiveToken(ctx context.Context, conn *websocket.Conn) string {
	ctx, cancel := context.WithTimeout(ctx, ioTimeout)
	defer cancel()
	_, data, err := conn.Read(ctx)
	if err != nil {
		return ""
	}
	var body struct {
		Token string `json:"token"`
	}
	if json.Unmarshal(data, &body) != nil {
		return ""
	}
	return body.Token
}

func send(ctx context.Context, conn *websocket.Conn, data []byte) error {
	ctx, cancel := context.WithTimeout(ctx, ioTimeout)
	defer cancel()
	return conn.Write(ctx, websocket.MessageText, data)
}

// stream sends the snapshot and then new messages until the client leaves or
// the subscriber is closed.
func stream(ctx context.Context, conn *websocket.Conn, sub *subscriber, snapshot any) {
	ctx = conn.CloseRead(ctx)
	first, err := json.Marshal(snapshot)
	if err != nil || send(ctx, conn, first) != nil {
		return
	}
	ping := time.NewTicker(pingEvery)
	defer ping.Stop()
	for {
		select {
		case <-ctx.Done():
			return
		case <-sub.closed:
			_ = conn.Close(sub.code, "")
			return
		case data := <-sub.messages:
			if send(ctx, conn, data) != nil {
				return
			}
		case <-ping.C:
			pingCtx, cancel := context.WithTimeout(ctx, ioTimeout)
			err := conn.Ping(pingCtx)
			cancel()
			if err != nil {
				return
			}
		}
	}
}

// closeFailed ends a channel after an error on the server. The usual JSON
// answer is not possible any more.
func closeFailed(conn *websocket.Conn, r *http.Request, err error) error {
	if r.Context().Err() == nil {
		slog.Error("live channel failed", "path", r.URL.Path, "error", err)
	}
	_ = conn.Close(websocket.StatusInternalError, "")
	return nil
}
