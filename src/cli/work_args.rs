//! Small work-action grammar shared by humans and coordinating agents.
use clap::{Args, Subcommand};

#[derive(Debug, Args)]
pub struct WorkArgs {
    #[command(subcommand)]
    pub command: WorkCommand,
}
#[derive(Debug, Subcommand)]
pub enum WorkCommand {
    /// Discuss and develop the approach without timing.
    Plan(WorkAtArgs),
    /// Mark the approach prepared for implementation without timing.
    Prepare(WorkAtArgs),
    /// Queue an issue without starting its clock.
    Queue(WorkAtArgs),
    /// Return an issue to Not queued and stop any clock.
    Unqueue(WorkAtArgs),
    /// Start or resume work, timing by default.
    Start(WorkStartArgs),
    /// Mark the current clockable phase paused and stop timing.
    Pause(WorkAtArgs),
    /// Resume timing in the current work state.
    Resume(WorkAtArgs),
    /// Enter a configured state and apply its clock policy.
    Set {
        #[command(flatten)]
        target: WorkAtArgs,
        state: String,
        #[arg(long)]
        reason: Option<String>,
        #[arg(long)]
        question: Option<String>,
    },
    /// Stop timing and wait for owner review or clarification.
    Await(WorkAwaitArgs),
    /// Correct a span's actual stop time (span numbers start at 1).
    Correct(WorkCorrectArgs),
    /// Show state, elapsed work and the span history.
    Show(WorkShowArgs),
}
#[derive(Debug, Args)]
pub struct WorkAtArgs {
    /// Require the issue version from work show --json or editor load.
    #[arg(long, value_name = "TOKEN")]
    pub expected: Option<String>,
    pub id: String,
    /// Actual transition time in UTC: YYYY-MM-DD HH:MM:SS; default is now.
    #[arg(long)]
    pub at: Option<String>,
}
#[derive(Debug, Args)]
pub struct WorkStartArgs {
    #[command(flatten)]
    pub target: WorkAtArgs,
    /// Change state without timing; stop a currently running clock.
    #[arg(long)]
    pub no_clock: bool,
    /// Optional short label for this work span.
    #[arg(long, conflicts_with = "no_clock")]
    pub activity: Option<String>,
}
#[derive(Debug, Args)]
pub struct WorkAwaitArgs {
    #[command(flatten)]
    pub target: WorkAtArgs,
    /// A reason configured for the awaiting-owner state.
    #[arg(long)]
    pub reason: String,
    /// Supply text when the selected reason defines a prompt.
    #[arg(long)]
    pub question: Option<String>,
}
#[derive(Debug, Args)]
pub struct WorkCorrectArgs {
    /// Require the issue version from work show --json or editor load.
    #[arg(long, value_name = "TOKEN")]
    pub expected: Option<String>,
    pub id: String,
    pub span: std::num::NonZeroUsize,
    /// Actual stop time in UTC: YYYY-MM-DD HH:MM:SS.
    #[arg(long)]
    pub stop: String,
}
#[derive(Debug, Args)]
pub struct WorkShowArgs {
    pub id: String,
    /// Compute elapsed time at this UTC instant (YYYY-MM-DD HH:MM:SS).
    #[arg(long)]
    pub at: Option<String>,
    /// Emit work schema 3 JSON with structured spans and the pending question.
    #[arg(long)]
    pub json: bool,
}
