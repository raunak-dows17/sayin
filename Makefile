.PHONY: install dev test lint format db-up db-local db-down docker-up mobile-get mobile-test

install:
	pnpm install
	cd apps/mobile && flutter pub get

dev:
	pnpm dev

test:
	pnpm test
	cd apps/mobile && flutter test

lint:
	pnpm lint
	cd apps/mobile && flutter analyze --fatal-infos

format:
	pnpm format
	cd apps/mobile && dart format lib test

db-up:
	docker compose up -d postgres redis

db-local:
	node scripts/setup-local-db.mjs

db-down:
	docker compose down

docker-up:
	docker compose up -d --build

mobile-get:
	cd apps/mobile && flutter pub get

mobile-test:
	cd apps/mobile && flutter test
