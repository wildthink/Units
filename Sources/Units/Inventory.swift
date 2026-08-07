//
//  Inventory.swift
//  Units
//
//  Created by Jason Jobe on 1/28/26.
//
import Foundation

// MARK: SKU for Inventory
public struct StockKeepingUnit: Identifiable, Codable, Sendable,
                                Equatable
{
    public var id: String
    public var thing: String
    public var measure: Measurement
}

public typealias SKU = StockKeepingUnit

public typealias StockAmount = Float32

public struct Stock: Codable, Sendable, Equatable {
    public var sku: SKU
    public var amount: StockAmount
}

// MARK: Inventory - a collection of Quamtum
public struct Inventory {
    public private(set) var items: [Stock]
    public var count: Int { items.count }
}

public extension Inventory {

    func adding(_ amount: StockAmount, sku: SKU) -> Self {
        var cp = self
        cp.add(amount, sku: sku)
        return self
    }
    
    func subtracting(_ amount: StockAmount, sku: SKU) -> Self {
        var newSelf = self
        newSelf.subtract(amount, sku: sku)
        return newSelf
    }

    mutating func add(_ amount: StockAmount, sku: SKU) {
        if let ndx = items.firstIndex(where: {$0.sku == sku} ) {
            items[ndx].amount += amount
        } else {
            items.append(Stock(sku: sku, amount: amount))
        }
    }

    mutating func subtract(_ amount: StockAmount, sku: SKU) {
        if let ndx = items.firstIndex(where: {$0.sku == sku} ) {
            items[ndx].amount -= amount
        } else {
            items.append(Stock(sku: sku, amount: -amount))
        }
    }
    
    mutating func add(_ stock: Stock) {
        if let ndx = items.firstIndex(where: {$0.sku == stock.sku} ) {
            items[ndx].amount += stock.amount
        } else {
            items.append(stock)
        }
    }
    
    mutating func subtract(_ stock: Stock) {
        if let ndx = items.firstIndex(where: {$0.sku == stock.sku} ) {
            items[ndx].amount -= stock.amount
        } else {
            var cp = stock
            cp.amount *= -1
            items.append(cp)
        }
    }

}

public extension Inventory {
    static func += (lhs: inout Self, rhs: Stock) {
        lhs.add(rhs)
    }
    static func -= (lhs: inout Self, rhs: Stock) {
        lhs.subtract(rhs)
    }
}

public extension Inventory {
    static func += (lhs: inout Self, rhs: Inventory) {
        rhs.items.forEach { lhs.add($0) }
    }

    static func -= (lhs: inout Self, rhs: Inventory) {
        rhs.items.forEach { lhs.subtract($0) }
    }

    static func + (lhs: Self, rhs: Inventory) -> Inventory {
        var result = lhs
        for element in rhs.items {
            result.add(element)
        }
        return result
    }
    
    // Scaling
    static func *= (lhs: inout Self, rhs: StockAmount) {
        for i in lhs.items.indices {
            lhs.items[i].amount *= rhs
        }
    }
    
    static func /= (lhs: inout Self, rhs: StockAmount) {
        for i in lhs.items.indices {
            lhs.items[i].amount /= rhs
        }
    }

    static func *= (lhs: inout Self, rhs: Double) {
        lhs *= Float32(rhs)
    }
    
    static func /= (lhs: inout Self, rhs: Double) {
        lhs /= Float32(rhs)
    }

}

// MARK: SKU Extenstion to URL
extension URL {
    /**
     A SKU URL has the scheme 'sku' and has the general format of
     sku:<host>/<id>:=material[25units]
     Guarenteed to create something
     */
    public init(sku: String) {
        self = Self.parse(sku: sku)
    }
    
    public static func parse(sku: String) -> URL {
        if sku.lowercased().hasPrefix("sku:") {
            if let url = URL(string: sku) {
                return url
            }
        }
        
        // Ensure we always create a valid URL with the `sku` scheme.
        // We build components and percent-encode the path so arbitrary SKU tokens are safe.
        var comps = URLComponents()
        comps.scheme = "sku"
        
        // Treat the whole string as the URL path
        // Valid URL MUST have single leading slash
        let rawPath = sku.hasPrefix("/") ? sku : "/" + sku
        // URLComponents expects path to be unescaped
        // it will handle encoding when producing .url
        comps.path = rawPath
        
        if let url = comps.url {
            return url
        }
        
        // Absolute fallback: construct from a minimally encoded string.
        // Replace spaces with %20 and remove illegal characters conservatively.
        let allowed = CharacterSet.urlPathAllowed.union(CharacterSet(charactersIn: "/"))
        let encodedPath = rawPath.unicodeScalars.map { allowed.contains($0) ? String($0) : String(format: "%%%02X", $0.value) }.joined()
        return URL(string: "sku:\\" + encodedPath)
        ?? URL(string: "sku:/UNKOWN")!
    }
}

#if PLAY_TIME
//import Playgrounds
//#Playground {
//    if let sku = URL(string: "sku:joe@wildthink.com/role[3]:=12345")
//    {
//        print("SKU:", sku)
//        print("SKU.path:", sku.path)
//    } else {
//        print("BAD")
//    }
//}
#endif
