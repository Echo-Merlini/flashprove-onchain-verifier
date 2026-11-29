#!/bin/bash
# GPU Groth16 proof of the FlashProve guest on one A100, Slurm + Singularity, no root, no Docker.
# Adjust the #SBATCH lines to your site. Usage:
#   WORK=/path/to/run REPO=$WORK/repo CONFIG=config/flashprove.json sbatch gpu-prove.sbatch
#SBATCH --job-name=fp-gpu-prove
#SBATCH --nodes=1
#SBATCH --ntasks=1
#SBATCH --cpus-per-task=32
#SBATCH --gres=gpu:1
#SBATCH --time=06:00:00
set -o pipefail; set +u
: "${WORK:?}" "${REPO:?}"; CONFIG=${CONFIG:-config/flashprove.json}
# sp1-gpu-server (downloaded by sp1-cuda into ~/.sp1/bin, release v6.10.0) needs glibc >= 2.34 and
# libcudart.so.12, so it runs inside NVIDIA's CUDA 12.8 runtime image (Ubuntu 24.04, glibc 2.39):
#   singularity pull $WORK/cuda-12.8-runtime-u24.sif docker://nvidia/cuda:12.8.0-runtime-ubuntu24.04
SIF=${SIF:-$WORK/cuda-12.8-runtime-u24.sif}
# Before the first run, from a node WITH internet (GPU nodes may have none):
#   1. pre-fetch ~/.sp1/bin/sp1-gpu-server:
#      https://github.com/succinctlabs/sp1/releases/download/v6.10.0/sp1_gpu_server_v6.10.0_x86_64.tar.gz
#   2. pre-install the Groth16 circuit (6.2 GB) where SP1 looks for it, and mark it complete:
#      curl -L https://sp1-circuits.s3-us-east-2.amazonaws.com/v6.1.0-groth16.tar.gz | tar -xz -C ~/.sp1/circuits/groth16/v6.1.0
#      touch ~/.sp1/circuits/groth16/v6.1.0/.complete
#      (Check its SP1VerifierGroth16.sol against sp1-contracts v6.1.0: sha256 48e1db5b…76d0.)
# Where `singularity --nv` binds no driver libraries, bind the host NVIDIA libraries by hand (only
# these, never the host glibc) and put them first on LD_LIBRARY_PATH:
NV=""; for l in /usr/lib64/libcuda.so.5* /usr/lib64/libnvidia-*.so.5*; do b=$(basename $l); v=${b#*.so.}; s=${b%.$v}.1
  case $b in libnvidia-nvvm*) s=${b%.$v}.4;; esac; NV="$NV -B $l:/hostnv/$b -B $l:/hostnv/$s"; done
NV="$NV -B /usr/bin/nvidia-smi:/usr/bin/nvidia-smi"
singularity exec $NV --env LD_LIBRARY_PATH=/hostnv $SIF nvidia-smi --query-gpu=name,memory.total,driver_version --format=csv,noheader
OUT=$WORK/out/gpu-$SLURM_JOB_ID; mkdir -p $OUT
# Any artifact present after the run must come from this run (a requeued job reuses the directory).
rm -f -- "${OUT:?}/bundle.bin" "${OUT:?}/proof.bytes" "${OUT:?}/public_values.bin" "${OUT:?}/summary.json" "${OUT:?}/prover.log"
singularity exec $NV -B $WORK -B $REPO --env LD_LIBRARY_PATH=/hostnv:/usr/local/cuda/lib64 $SIF bash -c "
  cd $REPO && ./zkvm-prover/target/release/fp-prover prove --root $REPO --config $CONFIG \
     --mode cuda --proof-mode groth16 --out $OUT" 2>&1 | tee $OUT/prover.log
RC=${PIPESTATUS[0]}
ls -la $OUT

# The job's exit status is the prover's, with one exception. The CUDA client aborts during shutdown
# (exit 134) AFTER the proof is written and verified. Accept 134 only if this job's own run wrote
# every artifact (they were removed above) and the prover logged both its local verification and
# the write to $OUT. Any other non-zero status, or a 134 without that evidence, fails the job.
fresh() { for f in bundle.bin proof.bytes public_values.bin summary.json; do [ -s "$OUT/$f" ] || return 1; done; }
if [ "$RC" -eq 0 ]; then
  echo "fp-prover exit 0"; exit 0
elif [ "$RC" -eq 134 ] && fresh && grep -q "^fp-prover: verified locally" $OUT/prover.log \
     && grep -qF "fp-prover: wrote $OUT" $OUT/prover.log; then
  echo "fp-prover exit 134 at shutdown after a verified proof: accepted (fresh artifacts, local verification logged)"
  exit 0
else
  echo "fp-prover FAILED: exit $RC; fresh artifacts: $(fresh && echo yes || echo no)" >&2
  exit ${RC:-1}
fi
