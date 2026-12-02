# Atajos de operación del laboratorio.
# Requiere bash, docker compose y (opcional) shellcheck/markdownlint.
SHELL := /bin/bash

COMPOSE_WEB   := infra/docker/web/docker-compose.yml
COMPOSE_PROXY := infra/docker/proxy/docker-compose.yml
COMPOSE_MON   := infra/docker/monitorizacion/docker-compose.yml
COMPOSE_NC    := infra/docker/nextcloud/docker-compose.yml

.PHONY: help lint up down ps logs backup restore-test healthcheck clean

help: ## Muestra esta ayuda
	@grep -E '^[a-zA-Z_-]+:.*?## ' $(MAKEFILE_LIST) | awk 'BEGIN{FS=":.*?## "}{printf "  \033[36m%-15s\033[0m %s\n", $$1, $$2}'

lint: ## Valida shell, compose y Markdown
	@if command -v shellcheck >/dev/null; then \
	  find infra -name '*.sh' -print0 | xargs -0 shellcheck -x; \
	else echo "shellcheck no instalado (se omite)"; fi
	@docker compose -f $(COMPOSE_WEB) config -q
	@docker compose -f $(COMPOSE_PROXY) config -q
	@docker compose -f $(COMPOSE_MON) config -q
	@docker compose -f $(COMPOSE_NC) config -q
	@if command -v markdownlint >/dev/null; then \
	  markdownlint README.md CONTRIBUTING.md SECURITY.md CHANGELOG.md 'docs/**/*.md'; \
	else echo "markdownlint no instalado (se omite)"; fi

up: ## Levanta web, proxy y monitorización
	docker compose -f $(COMPOSE_WEB) up -d
	docker compose -f $(COMPOSE_PROXY) up -d
	docker compose -f $(COMPOSE_MON) up -d

down: ## Para los stacks (conserva volúmenes)
	docker compose -f $(COMPOSE_MON) down
	docker compose -f $(COMPOSE_PROXY) down
	docker compose -f $(COMPOSE_WEB) down

ps: ## Estado de contenedores y healthchecks
	@docker compose -f $(COMPOSE_WEB) ps
	@docker compose -f $(COMPOSE_PROXY) ps
	@docker compose -f $(COMPOSE_MON) ps

logs: ## Últimas 100 líneas de cada stack
	@docker compose -f $(COMPOSE_WEB) logs --tail=100
	@docker compose -f $(COMPOSE_PROXY) logs --tail=100
	@docker compose -f $(COMPOSE_MON) logs --tail=100

healthcheck: ## Comprueba servicios críticos
	@bash infra/scripts/healthcheck.sh

backup: ## Ejecuta backup local + restic (requiere /etc/restic/env)
	@bash infra/backup/backup.sh

restore-test: ## Verifica integridad y restaura una muestra
	@bash infra/backup/restore-test.sh

clean: ## Elimina contenedores y volúmenes (¡destructivo!)
	@read -p "Esto borra datos de los stacks. ¿Continuar? [s/N] " r; [[ $$r == "s" ]] || exit 1
	docker compose -f $(COMPOSE_MON) down -v
	docker compose -f $(COMPOSE_PROXY) down -v
	docker compose -f $(COMPOSE_WEB) down -v
