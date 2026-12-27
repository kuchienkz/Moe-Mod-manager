/// The value of a variable (lower-case, `$` included) or of a word such as
/// `cursor_x`; null if unknown.
typedef ValueOf = double? Function(String name);

/// A 3DMigoto expression. `eval` gives null for unknown.
sealed class Expr {
  const Expr();

  double? eval(ValueOf of);

  /// Tells [add] every variable and word it reads.
  void names(void Function(String name) add) {}

  static final _token = RegExp(
    r'\s*(\$\\?[\w\\.]+|\d+\.?\d*|\.\d+|===|!==|==|!=|<=|>=|&&|\|\||//|\*\*|[-+*/%<>!()]|[A-Za-z_][\w\\.]*|\S)',
  );

  /// Parses [text]; anything it cannot read becomes an unknown value.
  ///
  /// [rename] maps names (lower-case) to other ones, e.g. of `local`
  /// variables.
  static Expr parse(String text, {String Function(String name)? rename}) {
    final tokens = [for (final m in _token.allMatches(text)) m.group(1)!];
    final p = _Parser(tokens, rename ?? (n) => n);
    final e = p.or();
    return p.done ? e : const UnknownExpr();
  }
}

final class NumExpr extends Expr {
  const NumExpr(this.value);
  final double value;
  @override
  double? eval(ValueOf of) => value;
}

final class TrueExpr extends Expr {
  const TrueExpr();
  @override
  double? eval(ValueOf of) => 1;
}

final class UnknownExpr extends Expr {
  const UnknownExpr();
  @override
  double? eval(ValueOf of) => null;
}

final class VarExpr extends Expr {
  const VarExpr(this.name);
  final String name;
  @override
  double? eval(ValueOf of) => of(name);
  @override
  void names(void Function(String name) add) => add(name);
}

final class _Not extends Expr {
  const _Not(this.e);
  final Expr e;
  @override
  void names(void Function(String name) add) => e.names(add);
  @override
  double? eval(ValueOf of) => switch (e.eval(of)) {
    null => null,
    final v => v == 0 ? 1 : 0,
  };
}

final class _Neg extends Expr {
  const _Neg(this.e);
  final Expr e;
  @override
  void names(void Function(String name) add) => e.names(add);
  @override
  double? eval(ValueOf of) => switch (e.eval(of)) {
    null => null,
    final v => -v,
  };
}

final class _Bin extends Expr {
  const _Bin(this.op, this.a, this.b);
  final String op;
  final Expr a;
  final Expr b;

  @override
  void names(void Function(String name) add) {
    a.names(add);
    b.names(add);
  }

  @override
  double? eval(ValueOf of) {
    final x = a.eval(of);
    if (op == '&&') {
      if (x == 0) return 0;
      final y = b.eval(of);
      if (y == 0) return 0;
      return x == null || y == null ? null : 1;
    }
    if (op == '||') {
      if (x != null && x != 0) return 1;
      final y = b.eval(of);
      if (y != null && y != 0) return 1;
      return x == null || y == null ? null : 0;
    }
    final y = b.eval(of);
    if (x == null || y == null) return null;
    double t(bool v) => v ? 1 : 0;
    return switch (op) {
      '==' || '===' => t(x == y),
      '!=' || '!==' => t(x != y),
      '<' => t(x < y),
      '<=' => t(x <= y),
      '>' => t(x > y),
      '>=' => t(x >= y),
      '+' => x + y,
      '-' => x - y,
      '*' => x * y,
      '/' => y == 0 ? null : x / y,
      '//' => y == 0 ? null : (x / y).floorToDouble(),
      '%' => y == 0 ? null : x % y,
      _ => null,
    };
  }
}

final class _Parser {
  _Parser(this.t, this.rename);
  final List<String> t;
  final String Function(String name) rename;
  int i = 0;

  bool get done => i == t.length;
  String? get peek => i < t.length ? t[i] : null;

  Expr _binary(List<String> ops, Expr Function() next) {
    var e = next();
    while (peek != null && ops.contains(peek)) {
      final op = t[i++];
      e = _Bin(op, e, next());
    }
    return e;
  }

  Expr or() => _binary(const ['||'], and);
  Expr and() => _binary(const ['&&'], eq);
  Expr eq() => _binary(const ['==', '!=', '===', '!=='], rel);
  Expr rel() => _binary(const ['<', '<=', '>', '>='], add);
  Expr add() => _binary(const ['+', '-'], mul);
  Expr mul() => _binary(const ['*', '/', '//', '%'], unary);

  Expr unary() {
    switch (peek) {
      case '!':
        i++;
        return _Not(unary());
      case '-':
        i++;
        return _Neg(unary());
      case '+':
        i++;
        return unary();
    }
    return atom();
  }

  static final _word = RegExp(r'^[A-Za-z_]');

  Expr atom() {
    final tok = peek;
    if (tok == null) return const UnknownExpr();
    i++;
    if (tok == '(') {
      final e = or();
      if (peek == ')') i++;
      return e;
    }
    if (tok.startsWith(r'$')) return VarExpr(rename(tok.toLowerCase()));
    final n = double.tryParse(tok);
    if (n != null) return NumExpr(n);
    // DRAW_TYPE, time, cursor_x, x87, …: whoever evaluates it may know.
    return _word.hasMatch(tok)
        ? VarExpr(tok.toLowerCase())
        : const UnknownExpr();
  }
}
