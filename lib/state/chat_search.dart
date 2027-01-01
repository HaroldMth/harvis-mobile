import 'tool_labels.dart';
import 'turn_presenter.dart';

enum ChatSearchFilter { all, files, commands, errors }

/// Filters turns in the chat by text and by kind of work.
List<TimelineTurn> filterTurns(List<TimelineTurn> turns, String query, ChatSearchFilter filter) {
  final q = query.trim().toLowerCase();
  if (q.isEmpty && filter == ChatSearchFilter.all) return turns;
  return turns.where((t) => _matches(t, q, filter)).toList();
}

bool _matches(TimelineTurn turn, String query, ChatSearchFilter filter) {
  if (turn is UserTurn) {
    if (filter != ChatSearchFilter.all) return false;
    return query.isEmpty || turn.message.text.toLowerCase().contains(query);
  }
  if (turn is SystemTurn) {
    if (filter != ChatSearchFilter.all) return false;
    final text = '${turn.message.text} ${turn.message.shellCommand ?? ''} ${turn.message.errorText ?? ''}'.toLowerCase();
    return query.isEmpty || text.contains(query);
  }
  if (turn is! AssistantTurn) return false;

  if (filter == ChatSearchFilter.errors) {
    final hasError = turn.errors.isNotEmpty || turn.errors.any((e) => e.toLowerCase().contains(query)) || turn.toolSteps.any((s) => s.isError);
    if (!hasError) return false;
    if (query.isEmpty) return true;
    if (turn.errors.any((e) => e.toLowerCase().contains(query))) return true;
    return turn.toolSteps.where((s) => s.isError).any((s) => _stepMatches(s, query));
  }

  final steps = turn.toolSteps.where((s) {
    switch (filter) {
      case ChatSearchFilter.files:
        return s.category == ToolCategory.read || s.category == ToolCategory.edit || s.filePath != null;
      case ChatSearchFilter.commands:
        return s.category == ToolCategory.shell || s.command != null;
      case ChatSearchFilter.errors:
        return s.isError;
      case ChatSearchFilter.all:
        return true;
    }
  }).toList();

  if (filter != ChatSearchFilter.all && steps.isEmpty) return false;
  if (query.isEmpty) return true;
  if (filter == ChatSearchFilter.all) {
    if (turn.fullText.toLowerCase().contains(query)) return true;
    if (turn.reasoningSteps.any((r) => r.toLowerCase().contains(query))) return true;
    if (turn.errors.any((e) => e.toLowerCase().contains(query))) return true;
    if (steps.any((s) => _stepMatches(s, query))) return true;
    return false;
  }
  return steps.any((s) => _stepMatches(s, query)) || (filter == ChatSearchFilter.errors && turn.errors.any((e) => e.toLowerCase().contains(query)));
}

bool _stepMatches(ToolStepItem s, String query) {
  return s.label.toLowerCase().contains(query) ||
      s.name.toLowerCase().contains(query) ||
      s.summary.toLowerCase().contains(query) ||
      (s.filePath ?? '').toLowerCase().contains(query) ||
      (s.command ?? '').toLowerCase().contains(query) ||
      s.outputText.toLowerCase().contains(query) ||
      (s.errorText ?? '').toLowerCase().contains(query);
}
