enum CollaboratorRight {
  view,
  edit;

  static CollaboratorRight fromJson(String value) => switch (value) {
    'view' => CollaboratorRight.view,
    'edit' => CollaboratorRight.edit,
    _ => throw ArgumentError('Unknown collaborator right: $value'),
  };

  String toJson() => name;
}

class NoteCollaborator {
  final String id;
  final String name;
  final String email;
  final CollaboratorRight right;

  const NoteCollaborator({
    required this.id,
    required this.name,
    required this.email,
    required this.right,
  });

  factory NoteCollaborator.fromJson(Map<String, dynamic> json) =>
      NoteCollaborator(
        id: json['id'] as String,
        name: json['name'] as String,
        email: json['email'] as String,
        right: CollaboratorRight.fromJson(json['right'] as String),
      );

  Map<String, dynamic> toJson() => {
    'id': id,
    'name': name,
    'email': email,
    'right': right.toJson(),
  };
}
