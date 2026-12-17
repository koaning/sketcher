.PHONY: deploy build run test build-site serve-site

# Build a release copy, install it into /Applications (override with APPS_DIR=...) and launch it.
deploy:
	scripts/deploy.sh

build:
	scripts/build-app.sh

run:
	scripts/run.sh

test:
	swift test

# Static docs site (docs/pages + docs/site) into site/, as published to GitHub Pages.
build-site:
	uv run scripts/build_site.py

# Build, then serve the docs on SITE_PORT (default 8090). SERVE_HOST=0.0.0.0 to share it.
SERVE_HOST ?= 127.0.0.1
serve-site: build-site
	python3 -m http.server $${SITE_PORT:-8090} --bind $(SERVE_HOST) --directory site
