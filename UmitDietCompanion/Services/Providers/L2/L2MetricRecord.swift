//
//  L2MetricRecord.swift
//  UmitDietCompanion
//
//  Persisted result of an L2 normalization or calculation.
//

import Foundation

struct L2MetricRecord: Identifiable {
    let id: UUID
    let metricKey: String
    let value: Double
    let unit: String?
    let periodStart: Date
    let periodEnd: Date
    let source: String
    let calculatedAt: Date
    let inputRecordIDs: [String]
    let calculationVersion: String
    let metadataJSON: String?

    init(
        id: UUID = UUID(),
        metricKey: String,
        value: Double,
        unit: String? = nil,
        periodStart: Date,
        periodEnd: Date,
        source: String,
        calculatedAt: Date = Date(),
        inputRecordIDs: [String] = [],
        calculationVersion: String,
        metadataJSON: String? = nil
    ) {
        self.id = id
        self.metricKey = metricKey
        self.value = value
        self.unit = unit
        self.periodStart = periodStart
        self.periodEnd = periodEnd
        self.source = source
        self.calculatedAt = calculatedAt
        self.inputRecordIDs = inputRecordIDs
        self.calculationVersion = calculationVersion
        self.metadataJSON = metadataJSON
    }
}
