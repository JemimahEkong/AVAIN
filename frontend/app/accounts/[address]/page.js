import { SubjectDetail } from "@/components/subject-detail";

export default function AccountDetailPage({ params }) {
  return <SubjectDetail address={params.address} mode="account" />;
}
