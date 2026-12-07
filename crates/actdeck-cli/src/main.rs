//! Small CLI to exercise the core engine without Flutter.
//!
//! Usage:
//!   cargo run -p actdeck-cli            # print demo show
//!   cargo run -p actdeck-cli -- run     # simulate running the demo show
//!   cargo run -p actdeck-cli -- play <file>  # play a file for 5 seconds

use actdeck_audio::{AudioEngine, PlayOptions};
use actdeck_core::{CueState, Engine, Show};

fn main() {
    let mut args = std::env::args().skip(1);
    let command = args.next().unwrap_or_else(|| "demo".to_string());
    match command.as_str() {
        "run" => run_demo(),
        "play" => play_file(args.next()),
        "help" | "--help" | "-h" => print_help(),
        _ => print_show(),
    }
}

fn print_help() {
    println!(
        "ActDeck CLI\n  demo  In cấu trúc show demo (mặc định)\n  run   Mô phỏng chạy toàn bộ cue\n  play <file>  Phát thử file audio 5 giây\n  help  Trợ giúp"
    );
}

fn play_file(path: Option<String>) {
    let Some(path) = path else {
        println!("Cần đường dẫn file: cargo run -p actdeck-cli -- play <file>");
        return;
    };

    let engine = AudioEngine::open();
    for _ in 0..30 {
        if engine.status().available {
            break;
        }
        std::thread::sleep(std::time::Duration::from_millis(100));
    }

    let status = engine.status();
    if !status.available {
        println!(
            "✘ Không mở được audio: {}",
            status.error.unwrap_or_else(|| "không rõ lỗi".to_string())
        );
        return;
    }

    println!(
        "▶ Thiết bị: {} · buffer {:.0} ms",
        status.device, status.buffer_ms
    );
    if !engine.play(
        "cli-preview",
        &path,
        PlayOptions {
            duration_secs: Some(5.0),
            ..PlayOptions::default()
        },
    ) {
        println!("✘ Không gửi được lệnh phát.");
        return;
    }

    std::thread::sleep(std::time::Duration::from_secs(5));
    engine.stop_all();
    let status = engine.status();
    if let Some(error) = status.error {
        println!("✘ {error}");
    } else {
        println!(
            "✔ Đã phát xong (GO → audio {:.1} ms).",
            status.start_latency_ms
        );
    }
}

fn print_show() {
    let show = Show::demo();
    println!("Show: {} ({} cue)", show.name, show.total_cues());
    for (act_index, act) in show.acts.iter().enumerate() {
        println!(
            "\n{}. {} ({} phút)",
            act_index + 1,
            act.name,
            act.estimated_minutes
        );
        if !act.notes.is_empty() {
            println!("   {}", act.notes);
        }
        for cue in &act.cues {
            let media = cue.media.as_deref().unwrap_or("-");
            println!(
                "   • [{}] {} — {:.0}s — {}",
                cue.kind.label(),
                cue.name,
                cue.duration_secs(),
                media
            );
        }
    }
}

fn run_demo() {
    let show = Show::demo();
    println!("▶ Chạy demo: {}\n", show.name);
    let mut engine = Engine::new(show);
    let mut now_ms: u32 = 0;
    let mut steps = 0;

    loop {
        let next_id = engine.next_cue_id().map(str::to_string);
        let Some(next_id) = next_id else {
            break;
        };
        let cue = engine
            .show()
            .find_cue(&next_id)
            .expect("cue in engine exists")
            .clone();

        let pre = engine.snapshot(now_ms);
        println!(
            "GO  → [{}] {}  (còn {} cue)",
            cue.kind.label(),
            cue.name,
            pre.total_cues as usize - engine.cursor_index()
        );
        engine.go(now_ms);

        // Jump close to the end of the cue, then tick to let auto-follow run.
        let duration_ms = (cue.duration_secs() * 1000.0) as u32;
        now_ms = now_ms.saturating_add(duration_ms.max(1));
        engine.tick(now_ms);

        let state = engine.state_of(&cue.id);
        if state != CueState::Done && state != CueState::Playing {
            println!("    state bất thường: {:?}", state);
        }

        steps += 1;
        if steps > 200 {
            println!("Dừng mô phỏng sau 200 bước.");
            break;
        }
    }

    let snapshot = engine.snapshot(now_ms);
    println!(
        "\n✔ Xong. {} cue đã chạy. Trạng thái cuối: {}",
        steps, snapshot.last_event
    );
}
