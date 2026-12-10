"use client";
import { useParams } from "next/navigation";
import { AuthGate } from "@/components/Auth";
import { BoardView } from "@/components/Board";

export default function BoardPage() {
  const { id } = useParams<{ id: string }>();
  return <AuthGate bar={false}>{(s, logout) => <BoardView key={id + ":" + s.user.id} boardId={id} session={s} logout={logout} />}</AuthGate>;
}
