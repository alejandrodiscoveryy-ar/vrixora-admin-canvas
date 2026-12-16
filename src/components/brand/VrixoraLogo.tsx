type Props = {
  variant?: "mark" | "lockup";
  className?: string;
  size?: number;
  alt?: string;
};

export function VrixoraLogo({ variant = "mark", className, size, alt = "Vrixora" }: Props) {
  const src =
    variant === "lockup"
      ? "/brand/vrixora-lockup.jpg"
      : "/brand/vrixora-mark-transparent.png";
  const style = size
    ? {
        height: size,
        width: variant === "mark" ? size : "auto",
        objectFit: "contain" as const,
      }
    : undefined;
  return (
    <img
      src={src}
      alt={alt}
      className={className}
      style={style}
      draggable={false}
    />
  );
}
