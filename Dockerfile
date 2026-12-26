FROM node:22-alpine AS ui
WORKDIR /src
COPY package*.json ./
RUN npm ci --no-audit --no-fund
COPY main.tsx style.css ./
RUN npm run build

FROM golang:1.25-alpine AS api
WORKDIR /src
COPY go.mod go.sum ./
RUN go mod download
COPY *.go ./
COPY --from=ui /src/build ./build
RUN CGO_ENABLED=0 go test ./... && CGO_ENABLED=0 go build -trimpath -o /dayleaf .

FROM alpine:3.23
RUN apk add --no-cache ca-certificates tzdata
ENV TZ=Asia/Shanghai
COPY --from=api /dayleaf /dayleaf
USER 65534:65534
EXPOSE 8080
ENTRYPOINT ["/dayleaf"]
