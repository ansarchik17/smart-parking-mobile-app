// Command parkit is the backend, the simulated camera and the tools of the
// administrator in one program.
package main

import (
	"context"
	"errors"
	"flag"
	"fmt"
	"log/slog"
	"net/http"
	"os"
	"os/signal"
	"syscall"
	"time"

	"golang.org/x/term"

	"github.com/ansarchik17/smart-parking-mobile-app/backend/internal/api"
	"github.com/ansarchik17/smart-parking-mobile-app/backend/internal/camera"
	"github.com/ansarchik17/smart-parking-mobile-app/backend/internal/store"
)

const usage = `parkit serve                  запустить сервер на порту 8000
parkit camera                 имитация камеры, см. parkit camera -h
parkit add-operator ИМЯ       создать оператора или сменить пароль
parkit entry-mode plate|app   как начинается стоянка: по камере или в приложении
`

const demoOperator = "operator"

func main() {
	ctx, stop := signal.NotifyContext(context.Background(), os.Interrupt, syscall.SIGTERM)
	defer stop()
	if err := run(ctx, os.Args[1:]); err != nil {
		fmt.Fprintln(os.Stderr, "parkit:", err)
		os.Exit(1)
	}
}

func run(ctx context.Context, args []string) error {
	switch {
	case len(args) == 1 && args[0] == "serve":
		return serve(ctx)
	case len(args) >= 1 && args[0] == "camera":
		return runCamera(ctx, args[1:])
	case len(args) == 2 && args[0] == "add-operator":
		return addOperator(ctx, args[1])
	case len(args) == 2 && args[0] == "entry-mode" && (args[1] == "plate" || args[1] == "app"):
		return setEntryMode(ctx, args[1])
	}
	return errors.New("неизвестная команда\n\n" + usage)
}

// secret reads a required setting.
func secret(name string) (string, error) {
	value := os.Getenv(name)
	if len(value) < 8 {
		return "", fmt.Errorf("задайте %s, не короче 8 символов", name)
	}
	return value, nil
}

func databaseURL() (string, error) {
	url := os.Getenv("PARKIT_DATABASE_URL")
	if url == "" {
		return "", errors.New("задайте PARKIT_DATABASE_URL")
	}
	return url, nil
}

func serve(ctx context.Context) error {
	url, err := databaseURL()
	if err != nil {
		return err
	}
	deviceToken, err := secret("PARKIT_DEVICE_TOKEN")
	if err != nil {
		return err
	}
	webhookSecret, err := secret("PARKIT_WEBHOOK_SECRET")
	if err != nil {
		return err
	}
	db, err := store.Open(ctx, url)
	if err != nil {
		return err
	}
	defer db.Close()
	if err := store.Seed(ctx, db, deviceToken); err != nil {
		return err
	}
	if password := os.Getenv("PARKIT_DEMO_OPERATOR_PASSWORD"); password != "" {
		if err := store.SaveOperator(ctx, db, demoOperator, password); err != nil {
			return err
		}
	}

	backend := api.New(db, api.Config{
		WebhookSecret: webhookSecret,
		DemoSMSCode:   os.Getenv("PARKIT_DEMO_SMS_CODE"),
	})
	go backend.Run(ctx)
	server := &http.Server{
		Addr:              ":8000",
		Handler:           backend.Handler(),
		ReadHeaderTimeout: 10 * time.Second,
	}
	failed := make(chan error, 1)
	go func() { failed <- server.ListenAndServe() }()
	slog.Info("listening", "address", server.Addr)
	select {
	case err := <-failed:
		return err
	case <-ctx.Done():
	}
	ctx, cancel := context.WithTimeout(context.Background(), 5*time.Second)
	defer cancel()
	return server.Shutdown(ctx)
}

func runCamera(ctx context.Context, args []string) error {
	flags := flag.NewFlagSet("camera", flag.ExitOnError)
	url := flags.String("url", "http://localhost:8000", "адрес сервера")
	parking := flags.Int("parking", store.PilotParkingID, "номер парковки")
	device := flags.String("device", store.PilotDeviceID, "имя устройства")
	traffic := flags.Bool("traffic", false, "случайные машины")
	if err := flags.Parse(args); err != nil {
		return err
	}
	token, err := secret("PARKIT_DEVICE_TOKEN")
	if err != nil {
		return err
	}
	cam, err := camera.New(ctx, *url, token, *parking, *device)
	if err != nil {
		return err
	}
	return cam.Run(ctx, os.Stdin, os.Stdout, *traffic)
}

func addOperator(ctx context.Context, login string) error {
	password, err := askPassword()
	if err != nil {
		return err
	}
	url, err := databaseURL()
	if err != nil {
		return err
	}
	db, err := store.Open(ctx, url)
	if err != nil {
		return err
	}
	defer db.Close()
	if err := store.SaveOperator(ctx, db, login, password); err != nil {
		return err
	}
	fmt.Printf("Оператор %s сохранён.\n", login)
	return nil
}

func askPassword() (string, error) {
	var typed [2]string
	for i, question := range []string{"Пароль: ", "Ещё раз: "} {
		fmt.Print(question)
		line, err := term.ReadPassword(int(os.Stdin.Fd()))
		fmt.Println()
		if err != nil {
			return "", fmt.Errorf("пароль вводится в терминале: %w", err)
		}
		typed[i] = string(line)
	}
	if typed[0] != typed[1] {
		return "", errors.New("пароли не совпадают")
	}
	return typed[0], nil
}

func setEntryMode(ctx context.Context, mode string) error {
	url, err := databaseURL()
	if err != nil {
		return err
	}
	db, err := store.Open(ctx, url)
	if err != nil {
		return err
	}
	defer db.Close()
	return store.SetEntryMode(ctx, db, mode)
}
