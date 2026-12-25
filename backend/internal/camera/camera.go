// Package camera pretends to be the edge device with cameras. It uses the same
// POST /ingest as the real device will, so the backend cannot tell the difference.
package camera

import (
	"bufio"
	"bytes"
	"context"
	"encoding/json"
	"fmt"
	"io"
	"math/rand/v2"
	"net/http"
	"strconv"
	"strings"
	"sync"
	"time"
)

const help = `
  occupy A3        машина заняла место
  free A3          место освободилось
  full             занять все места
  in 777ABA01      машина въехала
  in 777ABA01 130  машина въехала 130 минут назад
  in ?             въезд, номер не распознан
  out 777ABA01     машина подъехала к выезду, после оплаты: уехала
  offline, online  камера пропала, вернулась
  traffic on, off  случайные машины
  quit             выход (для выхода из docker attach: Ctrl+P, Ctrl+Q)
`

const (
	heartbeat = 5 * time.Second
	// unseenLabel is a space that the camera cannot see.
	unseenLabel = "A10"
)

type space struct {
	ID    int    `json:"id"`
	Label string `json:"label"`
}

type Camera struct {
	client          *http.Client
	url, token      string
	device          string
	spaces          []space
	mu              sync.Mutex // Guards the fields below and the order of observations.
	occupied        map[string]bool
	online, traffic bool
}

// New asks the backend for the spaces of the parking.
func New(ctx context.Context, url, token string, parking int, device string) (*Camera, error) {
	c := &Camera{
		client: &http.Client{Timeout: 5 * time.Second},
		url:    strings.TrimRight(url, "/"), token: token, device: device, online: true,
		occupied: map[string]bool{"A1": true, "A4": true, "A8": true, "B1": true, "B3": true, "B6": true},
	}
	body, err := c.call(ctx, http.MethodGet, fmt.Sprintf("/api/v1/parkings/%d/layout", parking), nil)
	if err != nil {
		return nil, err
	}
	return c, json.Unmarshal(body, &c.spaces)
}

func (c *Camera) call(ctx context.Context, method, path string, data any) ([]byte, error) {
	sent, err := json.Marshal(data)
	if err != nil {
		return nil, err
	}
	request, err := http.NewRequestWithContext(ctx, method, c.url+path, bytes.NewReader(sent))
	if err != nil {
		return nil, err
	}
	request.Header.Set("Authorization", "Bearer "+c.token)
	request.Header.Set("Content-Type", "application/json")
	response, err := c.client.Do(request)
	if err != nil {
		return nil, err
	}
	defer response.Body.Close()
	body, err := io.ReadAll(response.Body)
	if err != nil {
		return nil, err
	}
	if response.StatusCode != http.StatusOK {
		return nil, fmt.Errorf("%s: %s", response.Status, body)
	}
	return body, nil
}

func (c *Camera) send(ctx context.Context, kind string, items ...map[string]any) error {
	_, err := c.call(ctx, http.MethodPost, "/api/v1/ingest",
		map[string]any{"device_id": c.device, kind: items})
	return err
}

// update applies a change, if any, and sends the state of every space.
func (c *Camera) update(ctx context.Context, change func()) error {
	c.mu.Lock()
	defer c.mu.Unlock()
	if change != nil {
		change()
	}
	if !c.online {
		return nil
	}
	now := time.Now().UTC()
	items := make([]map[string]any, len(c.spaces))
	for i, s := range c.spaces {
		item := map[string]any{"space_id": s.ID, "observed_at": now}
		switch {
		case s.Label == unseenLabel:
			item["state"], item["reason"] = "unknown", "view_lost"
		case c.occupied[s.Label]:
			item["state"], item["confidence"] = "occupied", 0.97
		default:
			item["state"], item["confidence"] = "free", 0.97
		}
		items[i] = item
	}
	return c.send(ctx, "observations", items...)
}

func (c *Camera) gate(ctx context.Context, direction, plate string, minutesAgo int) error {
	event := map[string]any{
		"direction": direction, "recognized": true, "plate_text": plate, "confidence": 0.95,
		"occurred_at": time.Now().UTC().Add(-time.Duration(minutesAgo) * time.Minute),
	}
	if plate == "?" {
		event["recognized"], event["plate_text"], event["confidence"] = false, nil, 0.3
	}
	return c.send(ctx, "gate_events", event)
}

func (c *Camera) moveRandomCar() {
	if len(c.spaces) == 0 {
		return
	}
	if s := c.spaces[rand.IntN(len(c.spaces))]; s.Label != unseenLabel {
		c.occupied[s.Label] = !c.occupied[s.Label]
	}
}

func (c *Camera) hasSpace(label string) bool {
	for _, s := range c.spaces {
		if s.Label == label {
			return true
		}
	}
	return false
}

// execute runs one typed command. It returns false if there is no such command.
func (c *Camera) execute(ctx context.Context, words []string) (known bool, err error) {
	name, args := words[0], words[1:]
	switch {
	case (name == "occupy" || name == "free") && len(args) == 1 && c.hasSpace(strings.ToUpper(args[0])):
		return true, c.update(ctx, func() { c.occupied[strings.ToUpper(args[0])] = name == "occupy" })
	case name == "full" && len(args) == 0:
		return true, c.update(ctx, func() {
			for _, s := range c.spaces {
				c.occupied[s.Label] = true
			}
		})
	case (name == "in" || name == "out") && len(args) == 1:
		return true, c.gate(ctx, name, args[0], 0)
	case name == "in" && len(args) == 2:
		minutes, err := strconv.ParseUint(args[1], 10, 24)
		if err != nil {
			return false, nil
		}
		return true, c.gate(ctx, name, args[0], int(minutes))
	case (name == "offline" || name == "online") && len(args) == 0:
		return true, c.update(ctx, func() { c.online = name == "online" })
	case name == "traffic" && len(args) == 1 && (args[0] == "on" || args[0] == "off"):
		c.mu.Lock()
		defer c.mu.Unlock()
		c.traffic = args[0] == "on"
		return true, nil
	}
	return false, nil
}

// Run sends observations until ctx ends or "quit" is typed. Without a keyboard
// it just keeps sending.
func (c *Camera) Run(ctx context.Context, in io.Reader, out io.Writer, traffic bool) error {
	ctx, cancel := context.WithCancel(ctx)
	defer cancel()
	c.traffic = traffic
	go func() {
		if c.readCommands(ctx, in, out) {
			cancel()
		}
	}()
	ticker := time.NewTicker(heartbeat)
	defer ticker.Stop()
	for {
		err := c.update(ctx, func() {
			if c.traffic && rand.IntN(2) == 0 {
				c.moveRandomCar()
			}
		})
		if err != nil && ctx.Err() == nil {
			fmt.Fprintln(out, "Нет связи с сервером:", err)
		}
		select {
		case <-ctx.Done():
			return nil
		case <-ticker.C:
		}
	}
}

// readCommands returns true after "quit" and false when the input ends.
func (c *Camera) readCommands(ctx context.Context, in io.Reader, out io.Writer) (quit bool) {
	fmt.Fprintf(out, "Камера работает, мест: %d. Команды: help\n> ", len(c.spaces))
	lines := bufio.NewScanner(in)
	for lines.Scan() {
		words := strings.Fields(lines.Text())
		if len(words) > 0 {
			if words[0] == "quit" {
				return true
			}
			switch known, err := c.execute(ctx, words); {
			case err != nil:
				fmt.Fprintln(out, "Не получилось:", err)
			case known:
				fmt.Fprintln(out, "ok")
			default:
				fmt.Fprint(out, help)
			}
		}
		fmt.Fprint(out, "> ")
	}
	return false
}
