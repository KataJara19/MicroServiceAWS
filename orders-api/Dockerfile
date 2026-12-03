# Orders API - Go - Katalina Jaramillo
FROM golang:1.24-alpine AS build
WORKDIR /src
COPY go.mod ./
COPY main.go openapi.json ./
# go mod tidy descarga las dependencias y genera go.sum dentro de la imagen
RUN go mod tidy && CGO_ENABLED=0 go build -ldflags="-s -w" -o /orders-api .

FROM alpine:3.20
RUN apk add --no-cache ca-certificates && mkdir -p /data
COPY --from=build /orders-api /usr/local/bin/orders-api
ENV PORT=8002 \
    DB_ENGINE=sqlite \
    SQLITE_PATH=/data/orders.db
EXPOSE 8002
CMD ["orders-api"]
