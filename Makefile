.PHONY: deploy build run test

# Build a release copy, install it into /Applications (override with APPS_DIR=...) and launch it.
deploy:
	scripts/deploy.sh

build:
	scripts/build-app.sh

run:
	scripts/run.sh

test:
	swift test
