"use client";

import { useMemo } from "react";
import { useReadContract, useReadContracts } from "wagmi";

import { isConfigured } from "./config";
import { read } from "./contracts";
import { isAddress } from "./format";

const REFRESH = 15_000;

function resultOf(item) {
  return item?.status === "success" ? item.result : undefined;
}

/** The full scheme catalogue (bounded at 64 by the contract). */
export function useSchemes() {
  const query = useReadContract({
    ...read("schemeRegistry", "listSchemes", [0n, 64n]),
    query: { enabled: isConfigured, refetchInterval: REFRESH },
  });

  const schemes = useMemo(() => {
    const [ids, names, levels, actives] = query.data || [[], [], [], []];
    return (ids || []).map((id, i) => ({
      id,
      name: names[i],
      level: Number(levels[i]),
      active: Boolean(actives[i]),
    }));
  }, [query.data]);

  const byId = useMemo(() => new Map(schemes.map((s) => [s.id, s])), [schemes]);
  const strongestLevel = useMemo(
    () => schemes.reduce((max, s) => Math.max(max, s.level), 0),
    [schemes]
  );

  return { schemes, byId, strongestLevel, ...query };
}

export function useSchemeCount() {
  return useReadContract({
    ...read("schemeRegistry", "schemeCount"),
    query: { enabled: isConfigured, refetchInterval: REFRESH },
  });
}

/** Every registered subject with its live active scheme and declaration count. */
export function useSubjects() {
  const countQuery = useReadContract({
    ...read("capabilityRegistry", "subjectCount"),
    query: { enabled: isConfigured, refetchInterval: REFRESH },
  });

  const total = countQuery.data ? Number(countQuery.data) : 0;

  const listQuery = useReadContract({
    ...read("capabilityRegistry", "listSubjects", [0n, BigInt(Math.max(total, 1))]),
    query: { enabled: isConfigured && total > 0, refetchInterval: REFRESH },
  });

  const [addresses = [], kinds = []] = listQuery.data || [];

  const detailContracts = useMemo(
    () =>
      addresses.flatMap((address) => [
        read("capabilityRegistry", "subjectInfo", [address]),
        read("capabilityRegistry", "declarationCount", [address]),
      ]),
    [addresses]
  );

  const detailQuery = useReadContracts({
    contracts: detailContracts,
    query: { enabled: isConfigured && addresses.length > 0, refetchInterval: REFRESH },
  });

  const subjects = useMemo(() => {
    const results = detailQuery.data || [];
    return addresses.map((address, i) => {
      const info = resultOf(results[i * 2]) || [];
      const declarations = resultOf(results[i * 2 + 1]);
      return {
        address,
        kind: Number(info[0] ?? kinds[i] ?? 0),
        activeScheme: info[1],
        keyVersion: Number(info[2] ?? 0),
        updatedAt: Number(info[4] ?? 0),
        declarations: declarations === undefined ? null : Number(declarations),
      };
    });
  }, [addresses, kinds, detailQuery.data]);

  return {
    subjects,
    total,
    isLoading: countQuery.isLoading || listQuery.isLoading || detailQuery.isLoading,
    isError: countQuery.isError || listQuery.isError || detailQuery.isError,
    error: countQuery.error || listQuery.error || detailQuery.error,
    refetch: () => {
      countQuery.refetch();
      listQuery.refetch();
      detailQuery.refetch();
    },
  };
}

/** One subject: identity, capabilities and any open migration request. */
export function useSubject(address) {
  const enabled = isConfigured && isAddress(address);
  const target = enabled ? address : undefined;

  const infoQuery = useReadContract({
    ...read("capabilityRegistry", "subjectInfo", [target]),
    query: { enabled, refetchInterval: REFRESH },
  });

  const capsQuery = useReadContract({
    ...read("capabilityRegistry", "capabilitiesOf", [target]),
    query: { enabled, refetchInterval: REFRESH },
  });

  const openQuery = useReadContract({
    ...read("migrationManager", "openRequestOf", [target]),
    query: { enabled, refetchInterval: REFRESH },
  });

  const info = infoQuery.data;
  const [ids = [], levels = [], attested = []] = capsQuery.data || [];

  const declarations = useMemo(
    () =>
      (ids || []).map((id, i) => ({
        id,
        level: Number(levels[i]),
        attested: Boolean(attested[i]),
      })),
    [ids, levels, attested]
  );

  const subject = info
    ? {
        kind: Number(info[0]),
        activeScheme: info[1],
        keyVersion: Number(info[2]),
        registered: Boolean(info[3]),
        updatedAt: Number(info[4]),
        declarations,
      }
    : null;

  return {
    subject,
    declarations,
    openRequestId: openQuery.data ? Number(openQuery.data) : 0,
    isLoading: infoQuery.isLoading || capsQuery.isLoading,
    isError: infoQuery.isError || capsQuery.isError,
    error: infoQuery.error || capsQuery.error,
    refetch: () => {
      infoQuery.refetch();
      capsQuery.refetch();
      openQuery.refetch();
    },
  };
}

/** ActivityLog ring buffer, newest first. */
export function useActivity(limit = 256) {
  return useReadContract({
    ...read("activityLog", "recent", [BigInt(limit)]),
    query: { enabled: isConfigured, refetchInterval: REFRESH },
  });
}

/** The policy gate's identity and whether its netlist still matches the pin. */
export function useGateHealth() {
  const contracts = useMemo(
    () =>
      isConfigured
        ? [
            read("policyGate", "netlistIntact"),
            read("policyGate", "netlistDigest"),
            read("policyGate", "circuitId"),
            read("policyGate", "processor"),
            read("migrationManager", "requestCount"),
          ]
        : [],
    []
  );

  const query = useReadContracts({
    contracts,
    query: { enabled: isConfigured, refetchInterval: REFRESH },
  });

  const r = query.data || [];
  return {
    intact: resultOf(r[0]) ?? null,
    digest: resultOf(r[1]),
    circuitId: resultOf(r[2]) ? String(resultOf(r[2])) : null,
    processor: resultOf(r[3]),
    requestCount: resultOf(r[4]) ? Number(resultOf(r[4])) : 0,
    isLoading: query.isLoading,
    isError: query.isError,
    error: query.error,
  };
}

/** Migration requests for one account, scanned from the newest ids down. */
export function useAccountRequests(address, { limit = 40 } = {}) {
  const enabled = isConfigured && isAddress(address);

  const countQuery = useReadContract({
    ...read("migrationManager", "requestCount"),
    query: { enabled, refetchInterval: REFRESH },
  });

  const total = countQuery.data ? Number(countQuery.data) : 0;
  const first = Math.max(1, total - limit + 1);
  const count = total === 0 ? 0 : total - first + 1;

  const ids = useMemo(
    () => Array.from({ length: count }, (_, i) => BigInt(first + i)),
    [count, first]
  );

  const requestContracts = useMemo(
    () => ids.map((id) => read("migrationManager", "getRequest", [id])),
    [ids]
  );

  const requestsQuery = useReadContracts({
    contracts: requestContracts,
    query: { enabled: enabled && ids.length > 0, refetchInterval: REFRESH },
  });

  const requests = useMemo(() => {
    const rows = requestsQuery.data || [];
    return ids
      .map((id, i) => {
        const r = resultOf(rows[i]);
        if (!r) return null;
        return {
          id: Number(id),
          account: r[0],
          fromScheme: r[1],
          toScheme: r[2],
          fromKeyVersion: Number(r[3]),
          requestedAt: Number(r[4]),
          expiresAt: Number(r[5]),
          status: Number(r[6]),
        };
      })
      .filter((r) => r && r.account?.toLowerCase() === address?.toLowerCase())
      .sort((a, b) => b.id - a.id);
  }, [ids, requestsQuery.data, address]);

  const pendingIds = useMemo(
    () => requests.filter((r) => r.status === 1).map((r) => r.id),
    [requests]
  );

  const previewContracts = useMemo(
    () => pendingIds.map((id) => read("migrationManager", "previewRequest", [BigInt(id)])),
    [pendingIds]
  );

  const previewQuery = useReadContracts({
    contracts: previewContracts,
    query: { enabled: enabled && pendingIds.length > 0, refetchInterval: REFRESH },
  });

  const previews = useMemo(() => {
    const rows = previewQuery.data || [];
    return Object.fromEntries(
      pendingIds.map((id, i) => {
        const p = resultOf(rows[i]);
        return [id, p ? { allow: Boolean(p[0]), inputs: p[1], satisfied: p[2] } : null];
      })
    );
  }, [pendingIds, previewQuery.data]);

  return {
    requests,
    previews,
    totalScanned: ids.length,
    totalRequests: total,
    isLoading: countQuery.isLoading || requestsQuery.isLoading,
    isError: countQuery.isError || requestsQuery.isError,
    error: countQuery.error || requestsQuery.error,
    refetch: () => {
      countQuery.refetch();
      requestsQuery.refetch();
      previewQuery.refetch();
    },
  };
}

/** Circuit preview for every scheme an account could migrate to. */
export function useMigrationPreviewForAccount(address) {
  const { schemes } = useSchemes();
  const subjectQuery = useSubject(address);
  const activeScheme = subjectQuery.subject?.activeScheme;

  const candidates = useMemo(
    () => schemes.filter((s) => s.active && s.id !== activeScheme),
    [schemes, activeScheme]
  );

  const contracts = useMemo(
    () =>
      isAddress(address) && candidates.length
        ? candidates.map((s) => read("migrationManager", "previewMigrationDetailed", [address, s.id]))
        : [],
    [address, candidates]
  );

  const query = useReadContracts({
    contracts,
    query: { enabled: isConfigured && contracts.length > 0, refetchInterval: REFRESH },
  });

  const previews = useMemo(() => {
    const rows = query.data || [];
    return Object.fromEntries(
      candidates.map((s, i) => {
        const p = resultOf(rows[i]);
        return [s.id, p ? { allow: Boolean(p[0]), inputs: p[1], satisfied: p[2] } : null];
      })
    );
  }, [candidates, query.data]);

  return {
    candidates,
    previews,
    subject: subjectQuery.subject,
    isLoading: subjectQuery.isLoading || query.isLoading,
    isError: subjectQuery.isError || query.isError,
    error: subjectQuery.error || query.error,
    refetch: () => {
      subjectQuery.refetch();
      query.refetch();
    },
  };
}

/** Does the connected wallet hold a registrar role on the capability registry? */
export function useRegistrarStatus(address) {
  return useReadContract({
    ...read("capabilityRegistry", "isRegistrar", [address]),
    query: { enabled: isConfigured && isAddress(address) },
  });
}
