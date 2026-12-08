enum ClipAspectRatio {
  vertical('9:16', 9 / 16),
  square('1:1', 1),
  landscape('16:9', 16 / 9);

  const ClipAspectRatio(this.label, this.value);
  final String label;
  final double value;
}
