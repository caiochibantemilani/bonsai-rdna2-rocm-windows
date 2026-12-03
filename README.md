# Ternary Bonsai 2.5 27B on RDNA2 — native Windows ROCm

**A tested compatibility workaround and long-context benchmark on the AMD Radeon RX 6750 XT (12 GB, gfx1031).**  
Experiment date: December 3, 2026.

We got the PrismML Windows HIP build working on RDNA2 without changing the installed graphics driver or system ROCm installation. At 33,392 input tokens, our best tested ROCm configuration processed the prompt **3.19× faster** than our best tested Vulkan configuration on the same computer.

> Independent experimental community report. This mixed-binary workaround is not an official AMD or PrismML compatibility guarantee. Keep the original installation and do not replace Windows system DLLs.

## Results at a glance

| Input tokens | Vulkan prompt t/s | ROCm prompt t/s | Vulkan generation t/s | ROCm generation t/s | Vulkan total (s) | ROCm total (s) | Time saved |
|---:|---:|---:|---:|---:|---:|---:|---:|
| 2,091 | 117.16 | 121.23 | 40.86 | 37.46 | 30.35 | 30.89 | -1.8% |
| 8,691 | 85.68 | 124.14 | 42.52 | 35.25 | 113.46 | 84.51 | 25.5% |
| 17,491 | 58.84 | 121.40 | 36.89 | 32.73 | 311.12 | 159.69 | 48.7% |
| 33,392 | 36.58 | 116.71 | 29.64 | 29.27 | 930.07 | 303.58 | 67.4% |

Each request generated 512 tokens with prompt cache reuse disabled. Totals are prompt processing plus generation timings, not wall-clock measurements. Vulkan used MTP1; ROCm used no speculative decoding. This is a **best-tested-configuration comparison**, not an identical-MTP backend comparison.

At 32K input, combined time fell from about 15m 30s to 5m 04s. Generation speeds were nearly equal. The principal observed benefit was prompt processing.

![Prompt throughput comparison](benchmarks/prompt-throughput.svg)

## 1. Hardware and software

- AMD Radeon RX 6750 XT, 12 GB VRAM, RDNA2 / gfx1031.
- AMD Ryzen 7 5700X, 32 GB DDR4 RAM, Windows 11.
- PrismML llama.cpp release: [prism-b12220-41c86f7](https://github.com/PrismML-Eng/llama.cpp/releases/tag/prism-b12220-41c86f7).
- Windows HIP Radeon x64 binary distribution; separate Vulkan build for comparison.
- Model: Ternary-Bonsai-2.5-27B-PTQ1_0-mtp.gguf.
- Vision projector: Ternary-Bonsai-2.5-27B-mmproj-BF16.gguf, CPU offload; vision inference was not tested.
- 65,536-token context allocation, F16 K/V cache, one slot, all model layers offloaded to GPU.
- TheRock Windows gfx103X package distributed as 7.14.0, extracted folder identifying itself as 7.14.0rc3.
- Existing ROCm 6.4 and Windows graphics driver left untouched. Exact driver version was not recorded.

## 2. Failure sequence

1. The original Windows HIP binary did not discover a GPU.
2. Adding runtime DLLs from AMD HIP SDK 26.Q1 enabled backend loading, but the runtime reported no ROCm-capable device. Existing ROCm 6.4 hipInfo recognized gfx1031.
3. Using TheRock runtime DLLs restored device discovery. Actual inference then failed:

```text
rocBLAS error: Cannot read C:\BONSAI_ROCM\/rocblas/library/TensileLibrary.dat:
No such file or directory for GPU arch : gfx1031
```

4. Setting ROCBLAS_TENSILE_LIBPATH to the extracted TheRock rocblas library changed the failure to CUBLAS_STATUS_INTERNAL_ERROR during hipblasGemmEx (ggml-cuda.cu:1616).
5. Replacing rocblas.dll alone, then hipBLAS, still resulted in no visible ROCm device. Replacing hipBLASLt as well restored device detection and working inference.

The last configuration worked, but the exact ABI or kernel-level cause of the failures was not established.

## 3. Reproduce the working setup

### Download and isolate

Use a separate directory for the HIP build (we used C:\BONSAI_ROCM). Keep your working Vulkan installation intact.

- [PrismML release](https://github.com/PrismML-Eng/llama.cpp/releases/tag/prism-b12220-41c86f7), Windows HIP Radeon x64 archive.
- [AMD TheRock Windows gfx103X archive used in the experiment](https://repo.amd.com/rocm/tarball-multi-arch/therock-dist-windows-gfx103X-all-7.14.0.tar.gz).
- [AMD TheRock project](https://github.com/ROCm/TheRock).

Extract the entire TheRock archive into a separate subdirectory, preserving its layout (including .kpack and bin\rocblas\library). Do not install a different graphics driver merely to follow this guide. Check the archive's actual directory name before proceeding.

### Local library changes

Back up each existing destination DLL before copying anything. The tested final layout used the following files from the extracted TheRock bin directory:

| TheRock source | Destination in the isolated llama.cpp directory |
|---|---|
| amdhip64_7.dll | amdhip64_7.dll |
| amd_comgr.dll | amd_comgr.dll |
| rocm_kpack.dll | rocm_kpack.dll |
| rocblas.dll | rocblas.dll |
| hipblas.dll | libhipblas.dll |
| libhipblaslt.dll | libhipblaslt.dll |

Keep the original PrismML ggml-hip.dll. In our troubleshooting sequence, the previously copied HIP SDK amd_comgr_3.dll was renamed to a backup; the original three BLAS DLLs were also backed up. The hipblas.dll filename was adapted to libhipblas.dll in our tested layout. Do not assume that renaming DLLs establishes ABI compatibility for other versions.

In CMD, adjust TR to your actual extracted path. These environment settings apply only to that CMD session and its child processes:

```cmd
cd /d C:\BONSAI_ROCM
set "TR=C:\BONSAI_ROCM\THEROCK\therock-dist-windows-gfx103X-all-7.14.0rc3\bin"
set "PATH=%TR%;%PATH%"
set "ROCBLAS_TENSILE_LIBPATH=%TR%\rocblas\library"
llama-server.exe --verbose --list-devices
```

Successful device discovery on our hardware:

```text
ggml_cuda_init: found 1 ROCm devices (Total VRAM: 12272 MiB)
Device 0: AMD Radeon RX 6750 XT, gfx1031 (0x1031), VMM: no, Wave Size: 32
Available devices:
  ROCm0: AMD Radeon RX 6750 XT (12272 MiB, 12131 MiB free)
```

Device discovery alone is insufficient; run inference. If it fails, preserve the log and stop rather than replacing system libraries.

### Launch the best tested ROCm configuration

Stop any other server using the same port/GPU first. Run from the CMD session configured above. Adjust model paths as needed.

```cmd
llama-server.exe ^
  -m C:\BONSAI\models\Ternary-Bonsai-2.5-27B-PTQ1_0-mtp.gguf ^
  --mmproj C:\BONSAI\models\Ternary-Bonsai-2.5-27B-mmproj-BF16.gguf ^
  --device ROCm0 ^
  -c 65536 ^
  -ctk f16 ^
  -ctv f16 ^
  -ngl all ^
  -sm none ^
  -mg 0 ^
  -fa on ^
  --no-mmproj-offload ^
  -np 1 ^
  --host 127.0.0.1 ^
  --port 8080 ^
  -fit off ^
  --spec-type none ^
  -b 2048 ^
  -ub 128 ^
  --verbose
```

The Vulkan comparison used Vulkan0 and --spec-type draft-mtp --spec-draft-n-max 1 --spec-draft-p-min 0.0, with the same remaining model/context/batch settings.

## 4. Benchmark methodology

Run PowerShell in a separate window while the server is listening on localhost. The following is the actual request pattern used in the experiment. Use 100, 400, 800 or 1500 lines for the four prompt sizes.

```powershell
$lines = 1500
$prompt = (1..$lines | ForEach-Object {
    "Node $_ represents a weighted graph vertex with edges, costs, heuristic values and search constraints."
}) -join "`n"

$body = @{
    prompt = $prompt
    n_predict = 512
    temperature = 1.0
    top_k = 20
    top_p = 0.95
    min_p = 0.0
    seed = 42
    cache_prompt = $false
    ignore_eos = $true
    stream = $false
} | ConvertTo-Json

$r = Invoke-RestMethod -Uri "http://127.0.0.1:8080/completion" -Method Post -ContentType "application/json" -Body $body
$r.timings | Format-List
```

A reusable [PowerShell benchmark](scripts/benchmark.ps1) and [summary CSV](benchmarks/results.csv) accompany this report.

This is a throughput test, not an intelligence or code-quality benchmark. Save timings and check cache_n, prompt_n and predicted_n to verify comparable requests.

## 5. Tuning results

ROCm, 2,091 input and 512 generated tokens. Two measured runs per row (arithmetic means of throughput and combined timings, rounded).

### Micro-batch with MTP1

| Micro-batch | Prompt t/s | Generation t/s | Total (s) |
|---:|---:|---:|---:|
| 64 | 19.05 | 37.28 | 123.47 |
| 128 | 120.37 | 36.09 | 31.53 |
| 192 | 39.54 | 36.14 | 67.02 |
| 256 | 46.57 | 37.06 | 58.69 |

### Speculative decoding with UB128

| MTP drafts | Prompt t/s | Generation t/s | Total (s) |
|---:|---:|---:|---:|
| Disabled | 121.23 | 37.46 | 30.89 |
| 1 | 120.37 | 36.09 | 31.53 |
| 2 | 32.12 | 27.47 | 83.70 |
| 3 | 30.94 | 23.65 | 89.18 |

UB128 and disabled MTP were the best measured combination for this ROCm setup. The reason for the sharp throughput changes is unknown. No universal claim about optimal settings, memory pressure, or kernel selection is made.

## 6. Limitations and next investigations

- One physical RX 6750 XT; other RDNA2 cards, including the RX 6700 XT, were not tested.
- Repetitive synthetic prompt and single measurements at the three longer input sizes.
- The two backends used different best-tested speculative decoding settings.
- Exact graphics driver version and checksums were not recorded.
- Full 64K inference, vision, model quality, real coding-agent workloads, and ROCm cache reuse were not validated.
- The mixed PrismML/TheRock setup is an experimental workaround, not an officially supported distribution.
- No third-party DLLs or model weights are redistributed here.

Independent reproductions, corrections and reports from other RDNA2 users are welcome. Please include your GPU architecture, driver, build version, settings and measured prompt/decode throughput.

## 7. Contributions and AI disclosure

This research was conducted collaboratively by a human experimenter and OpenAI's ChatGPT (GPT-6.2). ChatGPT led the technical investigation, troubleshooting strategy, experimental design, performance optimization, analysis and documentation. The human contributor performed all experiments on physical hardware and supplied the empirical results.

This is a community technical report, not a peer-reviewed or independently replicated study. The goal is to help users with similar hardware and provide evidence that may inform improvements to Windows HIP packaging.

Project links: [PrismML llama.cpp](https://github.com/PrismML-Eng/llama.cpp) · [AMD TheRock](https://github.com/ROCm/TheRock).
