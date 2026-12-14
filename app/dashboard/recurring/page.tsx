import PageBackground from "../../components/PageBackground";
import RecurringChargesWithSession from "./RecurringChargesWithSession";


export default function RecurringChargesPage() {

  return (
    <PageBackground className="px-4 py-5 sm:px-6 sm:py-7 lg:px-8">
      <div className="mx-auto max-w-6xl">
        <RecurringChargesWithSession/>
      </div>
    </PageBackground>
  );
}
