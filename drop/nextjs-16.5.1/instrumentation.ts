export async function register() {
  if (process.env.NEXT_RUNTIME === "nodejs") {
    process.on("unhandledRejection", (e) => console.error("unhandledRejection", e));
    const { startSweeper } = await import("./lib/sweeper");
    startSweeper();
  }
}
