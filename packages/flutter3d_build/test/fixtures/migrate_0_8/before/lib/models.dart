/// The project's own `capturePhoto`. 1.0's facade exports one too; a library
/// importing both is ambiguous, and the migration hides the facade's.
String capturePhoto(String name) => 'photo:$name';
