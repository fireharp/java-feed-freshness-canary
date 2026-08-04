SHELL := /bin/bash
MAVEN := ./mvnw -s .mvn/settings.xml

.PHONY: validate bundle upload publish

validate:
	$(MAVEN) --batch-mode -Dgpg.skip=true validate

bundle:
	./scripts/release.sh bundle

upload:
	./scripts/release.sh upload

publish:
	@test -n "$(DEPLOYMENT_ID)" || { echo "DEPLOYMENT_ID is required" >&2; exit 2; }
	@test -n "$(CONFIRM_PUBLISH)" || { echo "CONFIRM_PUBLISH is required" >&2; exit 2; }
	./scripts/publish.sh "$(DEPLOYMENT_ID)" "$(CONFIRM_PUBLISH)"
