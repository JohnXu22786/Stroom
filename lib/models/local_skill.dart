/// A reusable, user-managed instruction that an assistant may be granted.
class LocalSkill {
  final String id;
  final String name;
  final String description;
  final String body;
  final int revision;

  const LocalSkill({
    required this.id,
    required this.name,
    required this.description,
    required this.body,
    this.revision = 1,
  });

  Map<String, Object?> toMap() => {
    'id': id,
    'name': name,
    'description': description,
    'body': body,
    'revision': revision,
  };

  factory LocalSkill.fromMap(Map<String, Object?> map) {
    final id = map['id'];
    final name = map['name'];
    final description = map['description'];
    final body = map['body'];
    final revision = map['revision'];
    if (id is! String ||
        !RegExp(r'^[A-Za-z0-9][A-Za-z0-9._:-]{0,127}$').hasMatch(id) ||
        name is! String ||
        name.trim().isEmpty ||
        name.trim().length > 120 ||
        name.contains('/') ||
        name.contains('\\') ||
        description is! String ||
        description.length > 500 ||
        body is! String ||
        body.trim().isEmpty ||
        body.length > 100000 ||
        revision is! int ||
        revision < 1) {
      throw const FormatException('Invalid local skill record.');
    }
    return LocalSkill(
      id: id,
      name: name.trim(),
      description: description.trim(),
      body: body.replaceAll('\r\n', '\n').replaceAll('\r', '\n'),
      revision: revision,
    );
  }
}
