/// Keeps the last answer, for work over the whole library that a page would repeat on every redraw.
final class Memo<Key: Equatable, Value> {
  private var last: (key: Key, value: Value)?
  func callAsFunction(_ key: Key, _ make: () -> Value) -> Value {
    if let last, last.key == key { return last.value }
    let value = make()
    last = (key, value)
    return value
  }
}
