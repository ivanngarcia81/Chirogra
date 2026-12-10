import CoreData
import SwiftData
import Testing
@testable import ChirograData

@Suite("Esquema de CloudKit")
struct CloudKitSchemaTests {
    @Test("El modelo de Core Data del esquema actual cumple las reglas de CloudKit")
    func modelFollowsCloudKitRules() throws {
        let model = try #require(NSManagedObjectModel.makeManagedObjectModel(for: SchemaV9.models))
        #expect(model.entities.count == SchemaV9.models.count)
        for entity in model.entities {
            for relationship in entity.relationshipsByName.values {
                #expect(relationship.inverseRelationship != nil, "\(entity.name ?? "").\(relationship.name) sin inversa")
                #expect(relationship.isOptional, "\(entity.name ?? "").\(relationship.name) no es opcional")
                #expect(relationship.deleteRule != .denyDeleteRule, "\(entity.name ?? "").\(relationship.name) con .deny")
            }
            for attribute in entity.attributesByName.values {
                #expect(attribute.isOptional || attribute.defaultValue != nil,
                        "\(entity.name ?? "").\(attribute.name) sin valor por defecto")
            }
            #expect(entity.uniquenessConstraints.isEmpty, "\(entity.name ?? "") con restricciones de unicidad")
        }
    }

    /// Core Data guarda cada propiedad en CloudKit como `CD_<nombre>` y pone en todos los registros sus propios campos
    /// `CD_…`. Una propiedad con el nombre de uno de ellos lo pisa: con `entityName` (esquema 2) el valor llegaba vacío a
    /// los otros aparatos y producción rechazaba la subida entera (SchemaV3.swift).
    @Test("Ninguna propiedad usa un nombre que Core Data reserva en CloudKit")
    func noReservedFieldNames() throws {
        // Los campos que Core Data pone en cada registro de CloudKit, y nombres de `NSObject`/`NSManagedObject` que no
        // pueden ser propiedades de una entidad (esquema 4: también `description`).
        let reserved: Set<String> = ["entityName", "moveReceipt", "recordName", "recordID", "recordType",
                                     "description", "debugDescription", "hash", "superclass", "className", "objectID", "entity",
                                     "managedObjectContext", "isFault", "isDeleted", "isInserted", "isUpdated", "hasChanges",
                                     "changedValues", "faultingState", "hasPersistentChangedValues", "self", "zone"]
        let model = try #require(NSManagedObjectModel.makeManagedObjectModel(for: SchemaV9.models))
        for entity in model.entities {
            for name in entity.propertiesByName.keys {
                #expect(!reserved.contains(name), "\(entity.name ?? "").\(name) choca con un campo reservado de CloudKit")
            }
        }
    }

    /// Con CloudKit, Core Data no deja renombrar propiedades al migrar («Properties cannot be renamed in stores that are
    /// used with CloudKit»): `subjectEntity` es una propiedad nueva y el valor lo copia la migración a medida.
    @Test("El historial guarda la entidad en subjectEntity, sin renombrar ninguna propiedad")
    func auditEventSubject() throws {
        let model = try #require(NSManagedObjectModel.makeManagedObjectModel(for: SchemaV9.models))
        let audit = try #require(model.entitiesByName["AuditEvent"])
        #expect(audit.attributesByName["subjectEntity"] != nil)
        #expect(audit.attributesByName["entityName"] == nil)
        for entity in model.entities {
            for (name, property) in entity.propertiesByName {
                #expect(property.renamingIdentifier == nil || property.renamingIdentifier == name,
                        "\(entity.name ?? "").\(name) renombrada: CloudKit no lo admite")
            }
        }
    }

    /// En Producción solo se puede **añadir** (7-nov-2026): ninguna propiedad de un esquema desaparece ni cambia de tipo
    /// en el siguiente, y lo nuevo es opcional o tiene valor por defecto (lo comprueba `modelFollowsCloudKitRules`).
    static func expectOnlyAdds(from oldModels: [any PersistentModel.Type], to newModels: [any PersistentModel.Type]) throws -> (old: NSManagedObjectModel, new: NSManagedObjectModel) {
        let old = try #require(NSManagedObjectModel.makeManagedObjectModel(for: oldModels))
        let new = try #require(NSManagedObjectModel.makeManagedObjectModel(for: newModels))
        for entity in old.entities {
            let name = try #require(entity.name)
            let current = try #require(new.entitiesByName[name], "falta la entidad \(name)")
            for (property, attribute) in entity.attributesByName {
                let now = current.attributesByName[property]
                #expect(now?.attributeType == attribute.attributeType, "\(name).\(property) cambió o falta")
                #expect(now?.allowsExternalBinaryDataStorage == attribute.allowsExternalBinaryDataStorage, "\(name).\(property)")
            }
            for (property, relationship) in entity.relationshipsByName {
                let now = current.relationshipsByName[property]
                #expect(now?.destinationEntity?.name == relationship.destinationEntity?.name, "\(name).\(property) cambió o falta")
                #expect(now?.isToMany == relationship.isToMany, "\(name).\(property)")
                #expect(now?.inverseRelationship?.name == relationship.inverseRelationship?.name, "\(name).\(property)")
            }
        }
        return (old, new)
    }

    @Test("El esquema 4 solo añade: nada del 3 se quita, se renombra ni cambia de tipo")
    func schema4OnlyAdds() throws {
        let (old, new) = try Self.expectOnlyAdds(from: SchemaV3.models, to: SchemaV4.models)
        // Todos los modelos salvo Company llevan la empresa.
        for entity in new.entities where entity.name != "Company" {
            #expect(entity.attributesByName["companyID"]?.attributeType == .UUIDAttributeType, "\(entity.name ?? "")")
        }
        #expect(Set(new.entities.compactMap(\.name)).subtracting(old.entities.compactMap(\.name))
                == ["BankTransaction", "BankRule", "BankImportProfile", "Reconciliation", "Budget", "BudgetLine"])
    }

    @Test("El esquema 5 solo añade: tres propiedades de texto con valor por defecto y ninguna entidad nueva")
    func schema5OnlyAdds() throws {
        let (old, new) = try Self.expectOnlyAdds(from: SchemaV4.models, to: SchemaV5.models)
        #expect(Set(new.entities.compactMap(\.name)) == Set(old.entities.compactMap(\.name)))
        var added: [String] = []
        for entity in new.entities {
            let name = try #require(entity.name)
            let before = try #require(old.entitiesByName[name])
            for property in entity.propertiesByName.keys where before.propertiesByName[property] == nil {
                added.append("\(name).\(property)")
                let attribute = try #require(entity.attributesByName[property])
                #expect(attribute.attributeType == .stringAttributeType && attribute.defaultValue as? String == "", "\(name).\(property)")
            }
        }
        #expect(Set(added) == ["AuditEvent.device", "AuditEvent.changeDetails", "BankTransaction.ignoreReason"])
    }

    @Test("El esquema 6 solo añade: tres entidades nuevas sin relaciones, con valor por defecto u opcional en todo")
    func schema6OnlyAdds() throws {
        let (old, new) = try Self.expectOnlyAdds(from: SchemaV5.models, to: SchemaV6.models)
        let added = Set(new.entities.compactMap(\.name)).subtracting(old.entities.compactMap(\.name))
        #expect(added == ["Appointment", "EstimatedTaxSetting", "EstimatedTaxPayment"])
        for name in added { #expect(try #require(new.entitiesByName[name]).relationshipsByName.isEmpty, "\(name)") }
    }

    @Test("El esquema 7 solo añade: tres entidades nuevas sin relaciones, con valor por defecto u opcional en todo")
    func schema7OnlyAdds() throws {
        let (old, new) = try Self.expectOnlyAdds(from: SchemaV6.models, to: SchemaV7.models)
        let added = Set(new.entities.compactMap(\.name)).subtracting(old.entities.compactMap(\.name))
        #expect(added == ["BankConnection", "BankFeed", "BankStatementDocument"])
        for name in added { #expect(try #require(new.entitiesByName[name]).relationshipsByName.isEmpty, "\(name)") }
    }

    @Test("El esquema 8 solo añade: dos propiedades de texto con valor por defecto en los movimientos del banco")
    func schema8OnlyAdds() throws {
        let (old, new) = try Self.expectOnlyAdds(from: SchemaV7.models, to: SchemaV8.models)
        #expect(Set(new.entities.compactMap(\.name)) == Set(old.entities.compactMap(\.name)))
        var added: [String] = []
        for entity in new.entities {
            let name = try #require(entity.name)
            let before = try #require(old.entitiesByName[name])
            for property in entity.propertiesByName.keys where before.propertiesByName[property] == nil {
                added.append("\(name).\(property)")
                let attribute = try #require(entity.attributesByName[property])
                #expect(attribute.attributeType == .stringAttributeType && attribute.defaultValue as? String == "", "\(name).\(property)")
            }
        }
        #expect(Set(added) == ["BankTransaction.merchantLogoURL", "BankTransaction.merchantCategory"])
    }

    /// Esquema 9: solo índices locales. Los tipos de registro de CloudKit salen de las entidades, sus atributos (nombre,
    /// tipo, opcional, valor por defecto) y sus relaciones; si todo eso es igual que en el 8, el esquema de CloudKit no
    /// cambia y no hay que desplegarlo. Los índices (`NSFetchIndexDescription`) y el modificador del hash no llegan a
    /// CloudKit.
    @Test("El esquema 9 tiene los mismos registros de CloudKit que el 8: nada añadido, quitado ni cambiado")
    func schema9SameCloudKitRecords() throws {
        let (old, new) = try Self.expectOnlyAdds(from: SchemaV8.models, to: SchemaV9.models)
        #expect(Set(new.entities.compactMap(\.name)) == Set(old.entities.compactMap(\.name)))
        for entity in new.entities {
            let name = try #require(entity.name)
            let before = try #require(old.entitiesByName[name])
            #expect(Set(entity.propertiesByName.keys) == Set(before.propertiesByName.keys), "\(name)")
            for (property, attribute) in entity.attributesByName {
                let was = try #require(before.attributesByName[property])
                #expect(attribute.attributeType == was.attributeType && attribute.isOptional == was.isOptional, "\(name).\(property)")
                // `Date()` y `UUID()` dan un valor por defecto distinto cada vez que se arma el modelo: basta con que lo haya.
                let changing = [.dateAttributeType, .UUIDAttributeType].contains(attribute.attributeType)
                #expect(changing ? (attribute.defaultValue == nil) == (was.defaultValue == nil)
                                 : (attribute.defaultValue as? NSObject) == (was.defaultValue as? NSObject), "\(name).\(property)")
            }
            for (property, relationship) in entity.relationshipsByName {
                let was = try #require(before.relationshipsByName[property])
                #expect(relationship.isOptional == was.isOptional && relationship.deleteRule == was.deleteRule, "\(name).\(property)")
            }
            #expect(entity.uniquenessConstraints.isEmpty)
        }
    }
}
