import Foundation

extension CleanNestADEJSONEncoder {
    func modelReviewJSON(_ ledger: LocalModelStorageLedgerSnapshot, limit: Int) -> JSONValue {
        guard let review = ledger.cacheReview else { return .null }
        func evidence(_ items: [LocalModelCacheReview.Item]) -> JSONValue {
            .object([
                "count": .number(Double(items.count)),
                "allocated_bytes": .number(Double(items.reduce(Int64(0)) { $0 + $1.allocatedBytes })),
                "tier": .string(SpaceSavingTier.reviewableAssets.rawValue),
                "items": .array(items.prefix(limit).map {
                    .object(["path": .string(redact($0.displayLocation)), "allocated_bytes": .number(Double($0.allocatedBytes))])
                })
            ])
        }
        return .object([
            "protected_bytes": .number(Double(review.protectedBytes)),
            "orphaned_hub_blobs": evidence(review.orphanedHubBlobs),
            "retired_kv_directories": evidence(review.retiredKVDirectories),
            "duplicate_families": .array(review.duplicateFamilies.prefix(limit).map { family in
                .object([
                    "family_key": .string(redact(family.key)),
                    "count": .number(Double(family.locations.count)),
                    "locations": .array(family.locations.prefix(min(8, limit)).map { .string(redact($0)) })
                ])
            })
        ])
    }

    func storageJSON(_ report: StorageSlimmingReport, limit: Int) -> JSONValue {
        let artifacts: [JSONValue] = report.artifacts.prefix(limit).map { item in
            .object([
                "worktree": .string(redact(item.worktree.path)),
                "path": .string(redact(item.directory.path)),
                "kind": .string(item.kind),
                "tier": .string(item.tier.rawValue),
                "allocated_bytes": .number(Double(item.allocatedBytes))
            ])
        }
        let revisions: [JSONValue] = report.revisions.prefix(limit).map { item in
            .object([
                "path": .string(redact(item.directory.path)),
                "family": .string(item.family),
                "revision": .number(Double(item.revision)),
                "disposition": .string(item.disposition.rawValue),
                "tier": .string(item.tier.rawValue),
                "allocated_bytes": .number(Double(item.allocatedBytes))
            ])
        }
        let models: [JSONValue] = report.models.entries.prefix(limit).map { entry in
            .object([
                "location": .string(redact(entry.displayLocation)),
                "family_key": .string(redact(entry.familyKey)),
                "exclusive_bytes": .number(Double(entry.exclusiveBytes)),
                "locked": .bool(entry.isLocked),
                "shield": entry.shield.map { .string($0.rawValue) } ?? .null
            ])
        }
        let advice: [JSONValue] = report.prescriptions.map { card in
            .object([
                "tool": .string(card.tool.rawValue), "configuration": .string(card.configuration),
                "snippet": .string(card.snippet), "guidance": .string(card.guidance),
                "worktree_count": .number(Double(card.worktreeCount)),
                "potential_avoided_bytes": .number(Double(card.potentialAvoidedBytes))
            ])
        }
        let stage = report.stage
        let layers: [JSONValue] = stage.layers.map { layer in
            .object([
                "category": .string(layer.category.rawValue), "tier": .string(layer.tier.rawValue),
                "allocated_bytes": .number(Double(layer.allocatedBytes)),
                "reclaimable_bytes": .number(Double(layer.reclaimableBytes)),
                "protected_bytes": .number(Double(layer.protectedBytes)),
                "prescription_count": .number(Double(layer.prescriptionCount)),
                "destination": .string(layer.destination.rawValue)
            ])
        }
        return .object([
            "artifacts": .array(artifacts), "toolchains": .array(revisions), "models": .array(models),
            "cache_review": modelReviewJSON(report.models, limit: limit), "prescriptions": .array(advice),
            "stage": .object([
                "allocated_bytes": .number(Double(stage.allocatedBytes)),
                "reclaimable_bytes": .number(Double(stage.reclaimableBytes)),
                "protected_bytes": .number(Double(stage.protectedBytes)),
                "prescription_count": .number(Double(stage.prescriptionCount)),
                "layers": .array(layers)
            ])
        ])
    }
}
