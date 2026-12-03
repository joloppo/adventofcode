//! Generate a large day-1 input: one 3-digit ID per line.
//!
//! 3 random IDs get a slightly higher chance, so the top 3 are clear even for
//! billions of lines. Prints the expected answer (product of the top 3 IDs).
//!
//! Build: rustc -O -o tmp/input_generate scripts/input_generate.rs
//! Usage: tmp/input_generate --lines 100000000 --output ../asm-user/tmp/input_large.txt [--seed 1]

use std::fs::File;
use std::io::Write;
use std::process::ExitCode;

const ID_FIRST: u64 = 100;
const IDS_COUNT: usize = 900; // 100..=999
const WEIGHT_NORMAL: u32 = 100;
const WEIGHTS_HEAVY: [u32; 3] = [103, 102, 101]; // 3 %, 2 %, 1 % more likely
const LINE_SIZE_BYTES: usize = 4; // "123\n"
const BUFFER_LINES: usize = 1 << 18; // 1 MiB per write

fn main() -> ExitCode {
    let arguments = match Arguments::parse() {
        Ok(arguments) => arguments,
        Err(message) => {
            eprintln!("{message}");
            eprintln!("Usage: input_generate --lines <count> --output <path> [--seed <number>]");
            return ExitCode::FAILURE;
        }
    };

    // weights: index into `slots` with a random number → an ID index, chosen by weight
    let mut random = SplitMix64 { state: arguments.seed };
    let mut weights = [WEIGHT_NORMAL; IDS_COUNT];
    let mut heavy_indexes = Vec::new();
    while heavy_indexes.len() < WEIGHTS_HEAVY.len() {
        let index = (random.next() % IDS_COUNT as u64) as usize;
        if !heavy_indexes.contains(&index) {
            weights[index] = WEIGHTS_HEAVY[heavy_indexes.len()];
            heavy_indexes.push(index);
        }
    }
    let mut slots: Vec<u16> = Vec::new();
    for (index, weight) in weights.iter().enumerate() {
        slots.extend(std::iter::repeat_n(index as u16, *weight as usize));
    }
    let slots_count = slots.len() as u64;

    // lines: the text for each ID, ready to copy
    let mut lines = [[0u8; LINE_SIZE_BYTES]; IDS_COUNT];
    for (index, line) in lines.iter_mut().enumerate() {
        let id = ID_FIRST + index as u64;
        *line = [b'0' + (id / 100) as u8, b'0' + (id / 10 % 10) as u8, b'0' + (id % 10) as u8, b'\n'];
    }

    // write
    let mut output = match File::create(&arguments.output) {
        Ok(file) => file,
        Err(error) => {
            eprintln!("Cannot create {}: {error}. Check the path.", arguments.output);
            return ExitCode::FAILURE;
        }
    };
    let mut counts = [0u64; IDS_COUNT];
    let mut buffer = vec![0u8; BUFFER_LINES * LINE_SIZE_BYTES];
    let mut lines_left = arguments.lines;
    while lines_left > 0 {
        let chunk_lines = lines_left.min(BUFFER_LINES as u64) as usize;
        for line_index in 0..chunk_lines {
            let index = slots[(random.next() % slots_count) as usize] as usize;
            counts[index] += 1;
            let start = line_index * LINE_SIZE_BYTES;
            buffer[start..start + LINE_SIZE_BYTES].copy_from_slice(&lines[index]);
        }
        if let Err(error) = output.write_all(&buffer[..chunk_lines * LINE_SIZE_BYTES]) {
            eprintln!("Cannot write {}: {error}. Check the free disk space.", arguments.output);
            return ExitCode::FAILURE;
        }
        lines_left -= chunk_lines as u64;
    }

    // answer
    let mut ranked: Vec<(u64, u64)> =
        counts.iter().enumerate().map(|(index, count)| (ID_FIRST + index as u64, *count)).collect();
    ranked.sort_by(|a, b| b.1.cmp(&a.1).then(a.0.cmp(&b.0)));
    let guard_top_unclear = ranked[2].1 == ranked[3].1;
    if guard_top_unclear {
        // The file has no clear answer, so it is of no use: remove it.
        drop(output);
        let _ = std::fs::remove_file(&arguments.output); // ER-1: a failed remove only leaves the file
        eprintln!("Third and fourth place have the same count. Use another --seed.");
        return ExitCode::FAILURE;
    }
    let product: u64 = ranked[..3].iter().map(|(id, _)| id).product();
    println!("wrote {} lines to {}", arguments.lines, arguments.output);
    println!("top 3 (id: count): {}: {}, {}: {}, {}: {}", ranked[0].0, ranked[0].1, ranked[1].0, ranked[1].1, ranked[2].0, ranked[2].1);
    println!("expected answer: {product}");
    ExitCode::SUCCESS
}

struct Arguments {
    lines: u64,
    output: String,
    seed: u64,
}

impl Arguments {
    fn parse() -> Result<Arguments, String> {
        let mut lines = None;
        let mut output = None;
        let mut seed = 1;
        let mut words = std::env::args().skip(1);
        while let Some(flag) = words.next() {
            let value = words.next().ok_or(format!("Flag {flag} needs a value."))?;
            match flag.as_str() {
                "--lines" => lines = Some(value.parse().map_err(|_| format!("--lines must be a number, not {value}."))?),
                "--output" => output = Some(value),
                "--seed" => seed = value.parse().map_err(|_| format!("--seed must be a number, not {value}."))?,
                _ => return Err(format!("Unknown flag {flag}.")),
            }
        }
        let lines: u64 = lines.ok_or("Flag --lines is missing.")?;
        if lines == 0 {
            return Err("--lines must be at least 1.".to_string());
        }
        Ok(Arguments { lines, output: output.ok_or("Flag --output is missing.")?, seed })
    }
}

/// Small, fast random number generator (SplitMix64). Not for security; good enough for test data.
struct SplitMix64 {
    state: u64,
}

impl SplitMix64 {
    fn next(&mut self) -> u64 {
        self.state = self.state.wrapping_add(0x9E37_79B9_7F4A_7C15);
        let mut z = self.state;
        z = (z ^ (z >> 30)).wrapping_mul(0xBF58_476D_1CE4_E5B9);
        z = (z ^ (z >> 27)).wrapping_mul(0x94D0_49BB_1331_11EB);
        z ^ (z >> 31)
    }
}
