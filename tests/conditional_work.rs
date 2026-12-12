//! Exercise guarded handoffs across independent CLI processes and editor loads.
use isled::{editor, filesystem::ProjectRoot};
use serde_json::{Value, json};
use std::{
    fs,
    process::{Command, Stdio},
};
use tempfile::TempDir;

fn command(root: &TempDir, args: &[&str]) -> Command {
    let mut cmd = Command::new(env!("CARGO_BIN_EXE_isled"));
    cmd.arg("--root").arg(root.path()).args(args);
    cmd
}
fn run(root: &TempDir, args: &[&str]) -> Vec<u8> {
    let out = command(root, args).output().unwrap();
    assert!(out.status.success(), "{args:?}: {out:?}");
    out.stdout
}
fn fixture() -> TempDir {
    let root = tempfile::tempdir().unwrap();
    run(&root, &["init"]);
    run(&root, &["add", "Model", "Build it.", "--kind", "feature"]);
    root
}
fn read(root: &TempDir) -> Value {
    serde_json::from_slice(&run(root, &["work", "show", "1", "--json"])).unwrap()
}
fn version(root: &TempDir) -> String {
    read(root)["version"].as_str().unwrap().into()
}
fn conflict(root: &TempDir, args: &[&str]) {
    let before = run(root, &["show", "1"]);
    let out = command(root, args).output().unwrap();
    assert_eq!(out.status.code(), Some(3), "{args:?}: {out:?}");
    assert!(out.stdout.is_empty());
    assert!(String::from_utf8_lossy(&out.stderr).contains("VERSION_CONFLICT"));
    assert_eq!(before, run(root, &["show", "1"]));
}
fn append(root: &TempDir, token: &str) -> String {
    let result: Value = serde_json::from_slice(&run(
        root,
        &[
            "evidence",
            "add",
            "1",
            "Checks passed.",
            "--json",
            "--expected",
            token,
        ],
    ))
    .unwrap();
    assert_eq!(result["id"], "0001");
    assert_eq!(result["version"], version(root));
    assert_ne!(result["version"], token);
    result["version"].as_str().unwrap().into()
}

#[test]
fn guarded_handoff_uses_the_committed_version_and_honors_clock_options() {
    let root = fixture();
    let token = version(&root);
    let next = append(&root, &token);
    conflict(
        &root,
        &["work", "set", "1", "in-progress", "--expected", &token],
    );
    run(
        &root,
        &[
            "work",
            "set",
            "1",
            "in-progress",
            "--at",
            "2026-01-01 10:00:00",
            "--expected",
            &next,
        ],
    );
    assert_eq!(read(&root)["running_since"], "2026-01-01 10:00:00");
    run(
        &root,
        &["work", "pause", "1", "--at", "2026-01-01 10:01:00"],
    );
    assert_eq!(read(&root)["recorded_seconds"], 60);
}

#[test]
fn holds_survive_both_conflict_windows_and_repeated_attempts() {
    for hold in [
        &[
            "work",
            "await",
            "1",
            "--reason",
            "clarification",
            "--question",
            "Which build?",
        ][..],
        &["work", "set", "1", "current-review"],
    ] {
        for after_append in [false, true] {
            let root = fixture();
            let defaults = String::from_utf8(run(&root, &["workflow", "show"])).unwrap();
            fs::write(
                root.path().join(".issues/workflow.toml"),
                format!(
                    "{defaults}\n[states.current-review]\nlabel='Current review'\nclock='auto'\n"
                ),
            )
            .unwrap();
            run(&root, &["work", "await", "1", "--reason", "review"]);
            let old = version(&root);
            let expected = if after_append {
                append(&root, &old)
            } else {
                old
            };
            run(&root, hold);
            for _ in 0..2 {
                if after_append {
                    conflict(
                        &root,
                        &["work", "set", "1", "in-progress", "--expected", &expected],
                    );
                } else {
                    conflict(
                        &root,
                        &[
                            "evidence",
                            "add",
                            "1",
                            "Checks passed.",
                            "--expected",
                            &expected,
                            "--json",
                        ],
                    );
                }
            }
            let source = String::from_utf8(run(&root, &["show", "1"])).unwrap();
            assert_eq!(
                source.matches("Checks passed.").count(),
                usize::from(after_append)
            );
            if hold[1] == "await" {
                assert_eq!(read(&root)["question"], "Which build?");
            } else {
                assert_eq!(read(&root)["state"], "current-review");
                assert_eq!(read(&root)["spans"].as_array().unwrap().len(), 1);
            }
        }
    }
}

#[test]
fn two_writers_can_only_start_one_span() {
    let root = fixture();
    let token = version(&root);
    let writers = ["Alice", "Bob"].map(|name| {
        command(
            &root,
            &[
                "work",
                "start",
                "1",
                "--activity",
                name,
                "--expected",
                &token,
            ],
        )
        .stdout(Stdio::piped())
        .stderr(Stdio::piped())
        .spawn()
        .unwrap()
    });
    let mut codes = writers.map(|child| child.wait_with_output().unwrap().status.code().unwrap());
    codes.sort();
    assert_eq!(codes, [0, 3]);
    assert_eq!(read(&root)["spans"].as_array().unwrap().len(), 1);
}

#[test]
fn large_editor_load_shares_token_and_legacy_drafts_conflict() {
    let root = fixture();
    let file = root.path().join(".issues/0001-model.md");
    let source = fs::read_to_string(&file)
        .unwrap()
        .replace("Build it.", &"Large text. ".repeat(25000));
    fs::write(&file, &source).unwrap();
    assert_eq!(run(&root, &["show", "1"]), source.as_bytes());
    let project = ProjectRoot::explicit(root.path()).unwrap();
    let load = editor::respond(
        &project,
        br#"{"schema_version":5,"mode":"load","id":"0001"}"#,
    );
    let token = version(&root);
    assert_eq!(token.len(), 64);
    assert!(
        token
            .bytes()
            .all(|b| b.is_ascii_hexdigit() && !b.is_ascii_uppercase())
    );
    assert_eq!(load["record"]["version"], token);
    let legacy = json!([source, []]).to_string();
    let save = |expected: &str| {
        editor::respond(&project,&serde_json::to_vec(&json!({"schema_version":5,"mode":"save","id":"0001","draft":load["record"]["draft"],"expected":expected})).unwrap())
    };
    for mode in ["load", "validate", "save"] {
        let mut request = json!({"schema_version":5,"mode":mode,"id":"0001","expected":legacy});
        if mode != "load" {
            request["draft"] = load["record"]["draft"].clone();
            request["draft"]["title"] = json!("Unsaved changes");
        }
        let result = editor::respond(&project, &serde_json::to_vec(&request).unwrap());
        assert_eq!(result["code"], "reload_required");
        assert_eq!(result["comparison"], load["record"]["draft"]);
        assert!(result.get("current").is_none());
        assert_eq!(fs::read_to_string(&file).unwrap(), source);
    }
    let mut unfinished = load["record"]["draft"].clone();
    unfinished["title"] = json!("");
    unfinished["blocking"] = json!([{"id":"9999","reason":"Unfinished"}]);
    for mode in ["validate", "save"] {
        let request = json!({"schema_version":5,"mode":mode,"id":"0001",
            "expected":legacy,"draft":unfinished});
        let result = editor::respond(&project, &serde_json::to_vec(&request).unwrap());
        assert_eq!(result["code"], "reload_required");
        assert_eq!(result["comparison"], load["record"]["draft"]);
        assert_eq!(fs::read_to_string(&file).unwrap(), source);
    }
    assert_eq!(save("unsupported")["code"], "reload_required");
    assert_eq!(save(&token)["ok"], true);
}

#[test]
fn incoming_reason_alone_invalidates_work_and_evidence() {
    let root = fixture();
    run(
        &root,
        &["add", "Consumer", "Use model.", "--kind", "feature"],
    );
    run(&root, &["wait", "add", "2", "1", "Old reason."]);
    let token = version(&root);
    let file = root.path().join(".issues/0002-consumer.md");
    fs::write(
        &file,
        fs::read_to_string(&file)
            .unwrap()
            .replace("Old reason.", "New reason."),
    )
    .unwrap();
    assert_ne!(token, version(&root));
    conflict(
        &root,
        &[
            "evidence",
            "add",
            "1",
            "Checks passed.",
            "--expected",
            &token,
        ],
    );
    conflict(&root, &["work", "queue", "1", "--expected", &token]);
    append(&root, &version(&root));
}

#[test]
fn prose_edits_invalidate_every_work_action() {
    let root = fixture();
    let old = version(&root);
    run(
        &root,
        &["statement", "append", "1", "Changed requirements."],
    );
    for mut args in [
        vec!["plan", "1"],
        vec!["prepare", "1"],
        vec!["queue", "1"],
        vec!["unqueue", "1"],
        vec!["start", "1"],
        vec!["pause", "1"],
        vec!["resume", "1"],
        vec!["await", "1", "--reason", "review"],
        vec!["set", "1", "prepared"],
        vec!["correct", "1", "1", "--stop", "2026-01-01 10:01:00"],
    ] {
        args.insert(0, "work");
        args.extend(["--expected", &old]);
        conflict(&root, &args);
    }
    conflict(&root, &["work", "start", "1", "--expected", "unsupported"]);
}

#[test]
fn a_new_question_also_wins_after_a_fresh_review_decision() {
    let root = fixture();
    run(&root, &["work", "await", "1", "--reason", "review"]);
    let mut expected = append(&root, &version(&root));
    for question in ["Which build?", "Which target?"] {
        run(
            &root,
            &[
                "work",
                "await",
                "1",
                "--reason",
                "clarification",
                "--question",
                question,
            ],
        );
        conflict(
            &root,
            &["work", "set", "1", "in-progress", "--expected", &expected],
        );
        assert_eq!(read(&root)["question"], question);
        if question == "Which build?" {
            // The first question was resolved and review was explicitly requested again.
            run(&root, &["work", "await", "1", "--reason", "review"]);
            let review = read(&root);
            assert_eq!(review["reason"], "review");
            expected = review["version"].as_str().unwrap().into();
        }
    }
    let source = String::from_utf8(run(&root, &["show", "1"])).unwrap();
    assert_eq!(source.matches("Checks passed.").count(), 1);
    assert_eq!(read(&root)["spans"], json!([]));
}

#[test]
fn ambiguous_incoming_records_cannot_supply_a_version() {
    let root = fixture();
    run(
        &root,
        &["add", "Consumer", "Use model.", "--kind", "feature"],
    );
    run(&root, &["wait", "add", "2", "1", "Required."]);
    let expected = version(&root);
    let issues = root.path().join(".issues");
    fs::copy(issues.join("0002-consumer.md"), issues.join("0002-copy.md")).unwrap();
    let before = run(&root, &["show", "1"]);
    for args in [
        &["work", "show", "1", "--json"][..],
        &["work", "start", "1", "--expected", &expected],
        &["evidence", "add", "1", "Checks passed.", "--json"],
    ] {
        let out = command(&root, args).output().unwrap();
        assert!(!out.status.success());
        assert!(out.stdout.is_empty());
        assert!(String::from_utf8_lossy(&out.stderr).contains("Duplicate issue"));
    }
    assert_eq!(before, run(&root, &["show", "1"]));
}
