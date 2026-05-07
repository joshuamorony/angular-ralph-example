# WORKFLOW.md

Guidelines for feature development, task tracking, and code review.

## Overview

- **Feature Branch Workflow:** All work happens on dedicated branches per track.
- **GitHub PR Reviews:** Changes are reviewed via GitHub Pull Requests.
- **Track Structure:** Features are organized into "Tracks" with detailed plans.
- **Task Tracking:** Strict status tracking in `plan.md` with commit SHAs.
- **No TDD Requirement:** Tests are encouraged but not strictly required before implementation.

## Track Structure

- **Location:** `conductor/tracks/<track_id>/`
- **Files:**
  - `spec.md`: High-level objectives, scope, success criteria.
  - `plan.md`: Detailed breakdown of phases and tasks.
- **Naming:** Track IDs must be descriptive (e.g., `feature_name_overhaul`).
- **Index:** All active tracks must be listed in `conductor/tracks.md`.

## Branch Convention

- **Format:** `feat/<track_id>`
- **Example:** `feat/feature_name_overhaul`
- **Scope:** One branch per track

## Task Lifecycle

1.  **Select Task:** Pick the next sequential task from the current phase in `plan.md`.
2.  **Mark In-Progress:** Change status from `[ ]` to `[~]`.
3.  **Implement:** Write the code to complete the task.
4.  **Verify:** Ensure tests pass (if applicable) and the feature works.
5.  **Commit Code:** Commit changes with a descriptive message (see Commit Guidelines).
6.  **Mark Complete:** Update `plan.md`:
    - Change status to `[x]`.
    - Append the short SHA of the implementation commit.
    - Example: `- [x] Task: Implement feature X a1b2c3d`
7.  **Commit Plan:** Commit the `plan.md` update separately.
    - Example: `chore(core): Mark feature X task complete`

## Commit Guidelines

**Format:** `<type>(<scope>): <description>`

- **Types:**

  - `feat`: New feature
  - `fix`: Bug fix
  - `refactor`: Code restructuring
  - `test`: Adding/updating tests
  - `docs`: Documentation changes
  - `style`: Formatting, semi-colons, etc.
  - `chore`: Maintenance, plan updates, checkpoints

- **Scopes:** `core`, `build`, `conductor`

- **Description:** Clear, concise, imperative mood.
- **Examples:**
  - `feat(core): Add feature X behavior`
  - `fix(core): Correct Y calculation`
  - `refactor(core): Simplify Z event handling`
  - `chore(core): Complete Phase 1 - <description>`

## Phase Completion & PR Process

1.  **Verify Phase:** Ensure all tasks in the phase are complete and the project's tests pass (see `AGENTS.md` → Build/Lint/Test Commands).
2.  **Push Branch:** Push the feature branch to origin.
3.  **Create PR:** Open a Pull Request (or update the existing PR if it was already created in a previous phase) on GitHub.

    - **Command:** `gh pr create --title "<Descriptive Title>" --body "<Summary>" --assignee @me`
    - **Body Format:**

      ```markdown
      ## Summary

      - Implemented feature X
      - Added Y
      - Updated Z

      ## Tasks

      - [x] Task 1
      - [x] Task 2
      ```

4.  **Wait for Review:** Notify the user the PR is ready.
5.  **Address Feedback:**
    - User provides the PR URL.
    - Fetch comments: `gh pr view <url> --json comments,reviews,reviewThreads`
    - Fix issues and push updates.
    - Re-request review if necessary.
6.  **Checkpoint:** Once approved:
    - Create a checkpoint commit: `chore(<scope>): Complete Phase <N> - <Description>`
    - Update `plan.md` with the checkpoint SHA for the phase.
7.  **Merge:** Merge the PR to main.

## Quality Gates (Pre-PR)

Before opening a PR, ensure (commands are defined in `AGENTS.md` → Build/Lint/Test Commands):

- [ ] The project's build command passes
- [ ] The project's typecheck command passes (if defined)
- [ ] Existing tests pass
- [ ] Code follows `AGENTS.md` style guidelines
- [ ] No temporary logging or debug code remains
