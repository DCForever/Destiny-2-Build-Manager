/// RFC-style CSV: commas, quotes, and newlines inside quoted fields.
List<List<String>> parseCsvTable(String input) {
  final rows = <List<String>>[];
  final row = <String>[];
  final field = StringBuffer();
  var quoted = false;
  var index = 0;
  while (index < input.length) {
    final step = _readCsv(input, index, quoted, field, row, rows);
    quoted = step.quoted;
    index = step.index;
  }
  if (quoted) {
    throw const FormatException('CSV quote is not closed');
  }
  if (field.isNotEmpty || row.isNotEmpty) {
    row.add(field.toString());
    rows.add(List<String>.from(row));
  }
  return rows;
}

({bool quoted, int index}) _readCsv(
  String input,
  int index,
  bool quoted,
  StringBuffer field,
  List<String> row,
  List<List<String>> rows,
) {
  final char = input[index];
  if (quoted) return _readQuoted(input, index, char, field);
  if (char == '"') return (quoted: true, index: index + 1);
  if (char == ',') {
    row.add(field.toString());
    field.clear();
    return (quoted: false, index: index + 1);
  }
  if (char == '\n' || char == '\r') {
    return _endRow(input, index, char, field, row, rows);
  }
  field.write(char);
  return (quoted: false, index: index + 1);
}

({bool quoted, int index}) _readQuoted(
  String input,
  int index,
  String char,
  StringBuffer field,
) {
  if (char == '"' && index + 1 < input.length && input[index + 1] == '"') {
    field.write('"');
    return (quoted: true, index: index + 2);
  }
  if (char == '"') return (quoted: false, index: index + 1);
  field.write(char);
  return (quoted: true, index: index + 1);
}

({bool quoted, int index}) _endRow(
  String input,
  int index,
  String char,
  StringBuffer field,
  List<String> row,
  List<List<String>> rows,
) {
  var next = index + 1;
  if (char == '\r' && next < input.length && input[next] == '\n') next++;
  row.add(field.toString());
  field.clear();
  if (row.length != 1 || row.single.isNotEmpty) {
    rows.add(List<String>.from(row));
  }
  row.clear();
  return (quoted: false, index: next);
}
