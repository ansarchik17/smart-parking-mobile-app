FROM golang:1.27-alpine AS build
WORKDIR /src
COPY go.mod go.sum ./
RUN go mod download
COPY . .
RUN CGO_ENABLED=0 go build -trimpath -ldflags="-s -w" -o /parkit ./cmd/parkit

FROM alpine:3.24
RUN adduser -S parkit
USER parkit
COPY --from=build /parkit /usr/local/bin/parkit
# One copy only: live updates are kept in the memory of one process.
ENTRYPOINT ["parkit"]
CMD ["serve"]
