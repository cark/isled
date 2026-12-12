//! Check the authoritative issue while the caller holds its publication lock.
use super::error::AppError;
use isled::{filesystem::StoreLock, issue::IssueId};

pub(super) fn read(
    lock: &StoreLock<'_>,
    id: IssueId,
    replacement: Option<&[u8]>,
) -> Result<String, AppError> {
    isled::editor::issue_version(lock, id, replacement).map_err(|e| AppError::Invocation(e.message))
}

pub(super) fn check(lock: &StoreLock<'_>, id: IssueId, expected: &str) -> Result<(), AppError> {
    if read(lock, id, None)? != expected {
        return Err(AppError::VersionConflict);
    }
    Ok(())
}
