export function isM1Enabled(env: Readonly<Record<string, string | undefined>> = process.env): boolean {
  const override = env.DINHEIRO_M1_ENABLED?.trim();
  return override ? override === 'true' : env.NODE_ENV === 'production';
}
