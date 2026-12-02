.PHONY: all build build-debug open run test verify check eval clean help

# Ensure standard Xcode toolchain is used by default to prevent Swift OSS toolchain / Apple SDK mismatch
ifeq ($(origin TOOLCHAINS),environment)
export TOOLCHAINS := default
else
export TOOLCHAINS ?= default
endif

APP_BUNDLE = build/InternalSoundRecorder.app

all: build

help:
	@echo "InternalSoundRecorder — Make Targets:"
	@echo "  make build       - Build universal release binary and package into macOS .app bundle"
	@echo "  make build-debug - Build debug binary with swift build"
	@echo "  make open        - Open the project in Xcode (open Package.swift)"
	@echo "  make run         - Launch the packaged macOS app bundle"
	@echo "  make verify      - Run all unit and fault-tolerance integration tests (user only)"
	@echo "  make check PHASE=N - Build and check the working tree for phase N"
	@echo "  make clean       - Clean build artifacts and temporary files"

build:
	@echo "==> Packaging macOS App Bundle..."
	@./Scripts/bundle_app.sh

SWIFT ?= xcrun --toolchain XcodeDefault swift

build-debug:
	@echo "==> Building Debug binary..."
	@$(SWIFT) build

open:
	@echo "==> Opening Package.swift in Xcode..."
	@open Package.swift

run: build
	@echo "==> Launching InternalSoundRecorder.app..."
	@open $(APP_BUNDLE)

# Run by the user in a terminal. Agents never run tests.
test: verify

verify:
	@./Scripts/verify.sh

check:
	@./Scripts/check.sh $(PHASE)

MODEL ?= openai_whisper-base
eval:
	@./Scripts/eval/run.sh $(MODEL) $(FILES)

clean:
	@echo "==> Cleaning build artifacts..."
	@rm -rf build .build
	@echo "==> Clean complete."
