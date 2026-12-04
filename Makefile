.PHONY: rust-lib test-rust test-swift test-e2e regression build app clean

RUST_LIB_DIR := target/release
RUST_LIB := $(RUST_LIB_DIR)/libisle_core.a
SWIFT_FLAGS := -Xlinker -L$(CURDIR)/$(RUST_LIB_DIR) -Xlinker -lisle_core -Xlinker -lsqlite3

rust-lib:
	MACOSX_DEPLOYMENT_TARGET=14.0 cargo build --release -p isle-core

test-rust:
	cargo fmt --check
	cargo clippy --workspace --all-targets -- -D warnings
	cargo test --workspace

test-swift: rust-lib
	swift test $(SWIFT_FLAGS)

test-e2e: rust-lib
	./Tests/E2E/run_regression.sh

regression: test-rust test-swift test-e2e

build: rust-lib
	swift build -c release $(SWIFT_FLAGS)

app: build
	mkdir -p build/Isle.app/Contents/MacOS build/Isle.app/Contents/Resources
	cp .build/release/Isle build/Isle.app/Contents/MacOS/Isle
	cp Resources/Info.plist build/Isle.app/Contents/Info.plist
	cp Resources/AppIcon.icns build/Isle.app/Contents/Resources/AppIcon.icns
	codesign --force --deep --sign - --identifier dev.isle.macos build/Isle.app
	@echo "Built build/Isle.app"

clean:
	cargo clean
	swift package clean
	rm -rf build
