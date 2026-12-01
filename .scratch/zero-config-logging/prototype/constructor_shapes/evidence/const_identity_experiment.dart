const defaultEmpty = <String>[];
void main() {
  const explicitEmpty = <String>[];
  print(identical(defaultEmpty, explicitEmpty));
}
