.PHONY: all build build-debug install open run reset-permissions test verify check eval clean help

-include .signing.mk
export SIGNING_IDENTITY ?= -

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
	@echo "  make install     - Build and install InternalSoundRecorder.app to /Applications"
	@echo "  make open        - Open the project in Xcode (open Package.swift)"
	@echo "  make run         - Launch the packaged macOS app bundle"
	@echo "  make reset-permissions - Reset macOS ScreenCapture, Microphone, and AudioCapture TCC entries"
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

install: build
	@echo "==> Installing $(APP_BUNDLE) to /Applications/InternalSoundRecorder.app..."
	@rm -rf /Applications/InternalSoundRecorder.app
	@ditto $(APP_BUNDLE) /Applications/InternalSoundRecorder.app
	@echo "==> Installed to /Applications/InternalSoundRecorder.app"

reset-permissions:
	@echo "==> Resetting TCC permissions for com.internalsoundrecorder.app..."
	@tccutil reset ScreenCapture com.internalsoundrecorder.app || true
	@tccutil reset Microphone com.internalsoundrecorder.app || true
	@tccutil reset AudioCapture com.internalsoundrecorder.app || true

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
