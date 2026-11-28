export class GlassTheme {
  static background(dark: boolean): string { return dark ? '#101923' : '#F4F7FB'; }
  static text(dark: boolean): string { return dark ? '#F1F6FC' : '#182D35'; }
  static secondary(dark: boolean): string { return dark ? '#AFBCCB' : '#607480'; }
  static surface(dark: boolean, opaque: boolean): string {
    if (opaque) { return dark ? '#24313E' : '#FFFFFF'; }
    return dark ? '#C4253443' : '#BFFFFFFF';
  }
  static stroke(dark: boolean): string { return dark ? '#395062' : '#EFFFFFFF'; }
  static accent(dark: boolean): string { return dark ? '#96DFD0' : '#246F61'; }
}
