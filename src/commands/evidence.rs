use super::content_publication::publish_content;
use super::error::AppError;
use super::issue_id::parse_issue_id;
use isled::cli::EvidenceCommand;
use isled::filesystem::{FilesystemError, ProjectRoot};
use isled::mutation::{self, SectionText};

pub(crate) fn run(
    arguments: isled::cli::EvidenceArgs,
    root: impl FnOnce() -> Result<ProjectRoot, FilesystemError>,
) -> Result<Vec<u8>, AppError> {
    match arguments.command {
        EvidenceCommand::Add(arguments) => {
            let id = parse_issue_id(&arguments.issue)?;
            let entries = arguments
                .text
                .iter()
                .map(|value| {
                    SectionText::try_parse(value).map_err(|_| {
                        AppError::Invocation("evidence text must be one non-empty line".into())
                    })
                })
                .collect::<Result<Vec<_>, _>>()?;
            let project = root()?;
            let lock = project.acquire_lock()?;
            if let Some(token) = arguments.expected {
                super::version::check(&lock, id, &token)?;
            }
            let records = lock.read_issue_records(id)?;
            let plan = mutation::evidence_add(&records, id, &entries)?;
            let version = arguments
                .json
                .then(|| {
                    super::version::read(&lock, id, plan.replacements().first().map(|r| r.bytes()))
                })
                .transpose()?;
            publish_content(lock, &records, id, &plan)?;
            if let Some(version) = version {
                return Ok(format!(
                    "{}\n",
                    serde_json::json!({"id":id.to_string(),"version":version})
                )
                .into_bytes());
            }
            Ok(format!("added evidence to issue {id}\n").into_bytes())
        }
    }
}
