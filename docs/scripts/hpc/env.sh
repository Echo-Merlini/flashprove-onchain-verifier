# Build environment for fp-prover on a Slurm HPC cluster without root or Docker. Source it before
# building. Set WORK to a large project directory (not a quota-limited $HOME).
#
# Recorded on Deucalion (EuroHPC, Rocky Linux 8.5, glibc 2.28), where the site's Lmod modules loaded
# as silent no-ops, so every tool comes from its official release:
#   Rust 1.100.0  rustup-init, checked against static.rust-lang.org/.../rustup-init.sha256
#   Go 1.25.3     go.dev tarball, checked against the sha256 in https://go.dev/dl/?mode=json
#   protoc 31.1   protocolbuffers/protobuf release zip
# bindgen (sp1-recursion-gnark-ffi, native gnark) needs libclang and its resource headers; point
# CLANG_ROOT at any Clang 18 install, and GCCCORE_LIB at a matching libstdc++ if libclang needs it.
: "${WORK:?set WORK to the run directory}"
: "${CLANG_ROOT:?set CLANG_ROOT to a Clang 18 install (lib/libclang.so, lib/clang/18/include)}"
export RUSTUP_HOME=$WORK/rustup CARGO_HOME=$WORK/cargo
export PATH=$WORK/go/bin:$WORK/protoc/bin:$WORK/cargo/bin:$PATH
export PROTOC=$WORK/protoc/bin/protoc GOPATH=$WORK/gopath GOCACHE=$WORK/gocache
export LIBCLANG_PATH=$CLANG_ROOT/lib BINDGEN_EXTRA_CLANG_ARGS="-I$CLANG_ROOT/lib/clang/18/include"
export LD_LIBRARY_PATH=$CLANG_ROOT/lib${GCCCORE_LIB:+:$GCCCORE_LIB}${LD_LIBRARY_PATH:+:$LD_LIBRARY_PATH}
unset RUSTFLAGS RUSTC_BOOTSTRAP CARGO_TARGET_DIR RUSTUP_TOOLCHAIN SP1_DOCKER_IMAGE
# Build (from the repository root):
#   cargo build --release --locked -p fp-hostlib --bins --features cuda,sp1-sdk/native-gnark \
#     --manifest-path zkvm-prover/Cargo.toml
