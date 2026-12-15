export const parseAdditionalPorts = (input: string, primary: number): number[] | null => {
  if (!input.trim()) return []
  const parts = input.trim().split(/[,，\s]+/)
  if (parts.length > 15 || parts.some((part) => !/^\d{1,5}$/.test(part))) return null
  const ports = parts.map(Number)
  if (ports.some((port) => port < 1 || port > 65535)) return null
  return new Set([primary, ...ports]).size === ports.length + 1 ? ports : null
}
