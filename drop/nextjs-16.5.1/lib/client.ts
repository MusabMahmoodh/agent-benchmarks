// Browser-side helpers. The UI authenticates with the HttpOnly session cookie set by signup/login.
export type User = { id: number; username: string };

export async function call<T = Record<string, unknown>>(method: string, path: string, body?: unknown): Promise<{ status: number; json: T & { error?: string } }> {
  try {
    const r = await fetch(path, { method, headers: body === undefined ? undefined : { "content-type": "application/json" }, body: body === undefined ? undefined : JSON.stringify(body), credentials: "same-origin", cache: "no-store" });
    let json = {} as T & { error?: string };
    try { json = await r.json(); } catch {}
    return { status: r.status, json };
  } catch {
    return { status: 0, json: { error: "network" } as T & { error?: string } };
  }
}

const MESSAGES: Record<string, string> = {
  unavailable: "One or more of those seats were just taken. Pick other seats.",
  payment_declined: "The payment was declined. Your seats are still held; you can try again.",
  payment_unavailable: "The payment provider did not answer. Your seats are still held; please try again.",
  hold_expired: "The hold ran out before it was paid for. The seats were released.",
  invalid_username: "Usernames are 3 to 32 characters: a-z, 0-9 and _.",
  invalid_password: "Passwords need at least 8 characters.",
  username_taken: "That username is taken.",
  invalid_credentials: "Wrong username or password.",
  unauthorized: "Please log in again.",
  busy: "The service is busy. Please try again in a moment.",
  network: "Could not reach the server. Please try again.",
  sold_out: "This event is sold out.",
  limit_exceeded: "That would be more tickets than one buyer may have for this event.",
  not_admitted: "It is not your turn yet: join the waiting room and wait to be let in.",
  invalid_quantity: "Pick between 1 and 8 tickets.",
  invalid_seats: "Pick between 1 and 8 seats.",
  above_cap: "That price is above the resale cap for this event.",
  already_listed: "This ticket is already listed.",
  sold: "This listing is no longer available.",
  own_listing: "This is your own listing.",
  invalid_price: "Enter a valid price.",
  payment_in_progress: "A payment for this hold is still in progress.",
};
export const explain = (code?: string) => (code && MESSAGES[code]) || (code ? `Something went wrong (${code}).` : "Something went wrong.");
export const money = (cents: number) => (cents / 100).toLocaleString("en-US", { style: "currency", currency: "USD" });
