import PageBackground from "../../components/PageBackground";
import RecurringChargesClient from "./RecurringChargesClient";
import { createClient } from "../../lib/supabase/server";

export default async function RecurringChargesPage() {
  const supabase = await createClient();
  const {
    data: { user },
    error,
  } = await supabase.auth.getUser();

  if (error || !user) {
    throw new Error("ログインが必要です");
  }

  return (
    <PageBackground className="px-4 py-5 sm:px-6 sm:py-7 lg:px-8">
      <div className="mx-auto max-w-6xl">
        <RecurringChargesClient userId={user.id} />
      </div>
    </PageBackground>
  );
}
