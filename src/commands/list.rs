use super::cached_read::with_cached_query;
use super::error::AppError;
use super::filters::{StatusDefault, parse_filters};
use isled::filesystem::{FilesystemError, ProjectRoot};

pub(crate) fn run(
    arguments: isled::cli::ListArgs,
    root: impl FnOnce() -> Result<ProjectRoot, FilesystemError>,
) -> Result<Vec<u8>, AppError> {
    let with_path = arguments.filters.with_path;
    let filters = parse_filters(arguments.filters, StatusDefault::Open)?;
    let project = root()?;
    let workflow =
        if arguments.with_work || filters.work_state.is_some() || filters.work_reason.is_some() {
            let workflow = isled::workflow::Workflow::read(&project)
                .map_err(AppError::Io)?
                .0;
            workflow
                .validate_filters(&filters)
                .map_err(AppError::Invocation)?;
            Some(workflow)
        } else {
            None
        };
    if with_path {
        project.ensure_tsv_output_path()?;
    }
    with_cached_query(&project, |cache| {
        let mut output = Vec::new();
        for summary in cache
            .list_summaries(&filters, arguments.paused)?
            .into_iter()
            .take(filters.limit.unwrap_or(usize::MAX))
        {
            let path = with_path
                .then(|| project.issue_path_bytes(summary.filename().as_bytes()))
                .transpose()?;
            output.extend(summary.render_with_work(
                path.as_deref(),
                workflow.as_ref().filter(|_| arguments.with_work),
            ));
        }
        Ok(output)
    })
}
