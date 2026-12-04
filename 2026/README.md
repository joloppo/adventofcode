# Advent of Code 2026

I'm learning arm64 assembly on macOS (Apple Silicon) with Advent of Code 2026. Each day is also solved in DuckDB SQL, to compare speed.

## Folders

| Folder | What is in it |
|---|---|
| `inputs/` | Puzzle inputs, one file per part: `01_01.txt` is day 1, part 1. |
| `asm-user/` | My own assembly solutions, plus the cheat sheet in `docs/`. |
| `asm/` | Reference solutions with heavy comments, and helper scripts. |
| `duckdb/` | SQL solutions for DuckDB. |

Build output and large generated inputs go in each folder's `tmp/`.

### `asm-user/`

- `src/day1.s`: day 1. It reads with `fscanf` and keeps the top 3 in one pass.
- `src/day1mmap.s`: day 1 again, but it maps the file with `mmap` and parses bytes itself (in progress).
- `docs/arm64_cheatsheet.html` and `.pdf`: the cheat sheet (see below).
- `docs/page_pageoff.html`: a short explanation of `@PAGE` and `@PAGEOFF`.

### `asm/`

- `src/day1.s`: the reference for day 1, with error checks and comments on every step.
- `scripts/cheatsheet_render.swift`: renders the cheat sheet HTML to an A4 PDF.
- `scripts/input_generate.rs`: generates large day-1 inputs with a known answer.
- `scripts/memory_latency.c`: measures cache, memory, system call and page fault latency on this Mac.

### `duckdb/`

- `day1.sql`: day 1 in SQL. The input path comes from the `INPUT` environment variable.

## Commands

The commands use [just](https://github.com/casey/just). Run them from inside the folder. `just` with no recipe lists them all.

`asm-user/` and `asm/`:

```sh
just run 1                # build and run day 1 on inputs/01_01.txt
just run 1mmap            # the same for src/day1mmap.s
just run-large 1 30g      # run on asm-user/tmp/input_30g.txt, with the time
just input 100000000      # generate asm-user/tmp/input_100000000.txt
```

`asm/` only:

```sh
just cheatsheet           # render the cheat sheet to PDF
just latency              # measure memory latency, 3 runs (about 3 minutes)
```

`duckdb/`:

```sh
just run 1                     # day 1 on its input
just run-large 1 30g           # on a large input, all cores
just run-large-single 1 30g    # the same, on 1 core
```

## The cheat sheet

`asm-user/docs/arm64_cheatsheet.pdf` is a printable A4 reference for arm64 assembly on macOS. It has 4 pages:

1. **Basics:** registers, arithmetic and compare, load and store, branches, how to call a C function, prologue and epilogue, and addresses and data.
2. **Advanced:** registers in detail, flags, conditional select (`csel` and related), more load and store forms, big constants, strings (`.ascii` and `.asciz`), the GOT, floating point and SIMD registers, system registers, and build and debug commands.
3. **Acronyms:** what each instruction, register, flag, file and tool name stands for.
4. **Memory speed:** load latency for L1, L2, the system level cache and DRAM, measured on this Mac (M5 Pro). Also the TLB, system calls, page faults, the store buffer, and a log-scale chart.

### Edit and rebuild

The HTML file is the source. Each page is one `<main class="sheet">`, styled with daisyUI and Tailwind. After an edit, rebuild the PDF:

```sh
cd asm && just cheatsheet
```

The renderer prints `fits` or `OVERFLOW` for each page, and fails if a page overflows. To fix an overflow, shorten text or lower the base font size in the HTML.

The page 4 numbers come from `just latency`, which saves its output in `asm/tmp/memory_latency.txt`.
