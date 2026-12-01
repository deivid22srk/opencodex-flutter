/// Review targets for `review/start` — parity with the Codex CLI, which can
/// review uncommitted changes, a base branch, a specific commit or free-form
/// instructions. Pure (no Flutter) so the payload shape is unit tested.
library;

/// The kind of review to run (mirrors the 0.172 `ReviewTarget` oneOf).
enum ReviewTargetKind { uncommittedChanges, baseBranch, commit, custom }

class ReviewTarget {
  const ReviewTarget._(this.kind, this.value, {this.label});

  /// Review the working tree (staged, unstaged and untracked files).
  const ReviewTarget.uncommittedChanges()
    : this._(ReviewTargetKind.uncommittedChanges, null);

  /// Review changes between the current branch and [branch].
  const ReviewTarget.baseBranch(String branch)
    : this._(ReviewTargetKind.baseBranch, branch);

  /// Review the changes introduced by [sha] (optional human label in [label]).
  const ReviewTarget.commit(String sha, {String? label})
    : this._(ReviewTargetKind.commit, sha, label: label);

  /// Free-form review instructions (old `codex review "prompt"`).
  const ReviewTarget.custom(String instructions)
    : this._(ReviewTargetKind.custom, instructions);

  final ReviewTargetKind kind;
  final String? value;
  final String? label;

  /// Wire payload (`ReviewTarget`) for `review/start`.
  Map<String, dynamic> toJson() => switch (kind) {
    ReviewTargetKind.uncommittedChanges => <String, dynamic>{
      'type': 'uncommittedChanges',
    },
    ReviewTargetKind.baseBranch => <String, dynamic>{
      'type': 'baseBranch',
      'branch': value ?? '',
    },
    ReviewTargetKind.commit => <String, dynamic>{
      'type': 'commit',
      'sha': value ?? '',
      if (label != null && label!.isNotEmpty) 'title': label,
    },
    ReviewTargetKind.custom => <String, dynamic>{
      'type': 'custom',
      'instructions': value ?? '',
    },
  };

  /// Whether the target has the data it needs (branch/sha/instructions).
  bool get isComplete => switch (kind) {
    ReviewTargetKind.uncommittedChanges => true,
    _ => (value ?? '').trim().isNotEmpty,
  };
}
