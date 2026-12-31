recordDef = true

global record GhostVehicles
    enum VehicleKind
        "locomotive"
        "locomotive_power"
        "locomotive_tractive"
        "wagon"
        "bus"
        "truck"
        "tram"
        "tram_locomotive"
        "tram_wagon"
        "ship"
        "plane"
        "helicopter"
    end

    enum Carrier
        "RAIL"
        "ROAD"
        "TRAM"
        "WATER"
        "AIR"
    end

    enum TransportMode
        "TRAIN"
        "ELECTRIC_TRAIN"
        "BUS"
        "TRUCK"
        "TRAM"
        "ELECTRIC_TRAM"
        "TRAM_TRACK"
        "ELECTRIC_TRAM_TRACK"
        "SMALL_SHIP"
        "SMALL_AIRCRAFT"
        "HELICOPTER"
    end

    enum CapacityKey
        "wagonCapacity"
        "busCapacity"
        "truckCapacity"
        "tramCapacity"
        "tramWagonCapacity"
        "shipCapacity"
        "planeCapacity"
        "helicopterCapacity"
    end

    record VehicleSpec
        kind: VehicleKind
        name: string
        description: string
        modelPath: string
        carrier: Carrier
        transportModes: {TransportMode}
        price: integer
        runningCosts: integer
        power: number
        tractiveEffort: number
        capacityKey: CapacityKey | nil
        groupFileName: string | nil
        iconBase: string | nil
    end

    enum EngineType
        "DIESEL"
    end

    enum ColliderType
        "BOX"
    end

    record Bounds
        bbMin: {number}
        bbMax: {number}
    end

    record Collider
        record Params
            halfExtents: {number}
        end
        type: ColliderType
        params: Params
        transf: {number}
    end

    record Node
        name: string
        children: {Node}
        transf: {number}
    end

    record Lod
        node: Node
        static: boolean
        visibleFrom: number
        visibleTo: number
    end

    record Engine
        power: number
        tractiveEffort: number
        type: EngineType
    end

    record LandVehicle
        engines: {Engine}
        topSpeed: number
        weightEmpty: number
        weightMaxPayload: number
        friction: number
        brakeDeceleration: number
    end

    record VehicleConfig
        record FakeBogie
            group: string
            offset: number
            position: number
        end
        axles: {string}
        fakeBogies: {{FakeBogie}}
        wheels: {string} | nil
        steeringParts: {string} | nil
        axleRadii: {number} | nil
        wheelRadii: {number} | nil
    end

    record WheeledVehicle
        config: VehicleConfig
    end

    record WaterVehicle
        area: number
        availPower: number
        maxRpm: number
        topSpeed: number
        weightEmpty: number
        weightMaxPayload: number
        waterLine: {{number}}
    end

    record AirVehicle
        record Gear
            position: {number}
            radius: number
        end
        config: VehicleConfig
        axles: {Gear}
        wheels: {Gear}
        hasFlaps: boolean
        isHelicopter: boolean
        maxThrust: number
        timeToFullThrust: number
        topSpeed: number
        weightEmpty: number
        weightMaxPayload: number
        wingArea: number
    end

    record TransportVehicle
        carrier: Carrier
        compartments: {ModelMetadata.TransportVehicle.Compartment}
        transportModes: {TransportMode}
        engineTransportModes: {TransportMode}
        filterTags: {string}
        loadSpeed: number
        reversible: boolean
        comfortFactor: number
        arrivalDelay: integer
        departureDelay: integer
        groupFileName: string | nil
    end

    record Emission
        score: number
        idle: number
        power: number
        speed: number
        unmaintained: number
    end

    record Emissions
        noise: Emission
        pollution: Emission
    end

    record SwayingWaying
        swayEnabled: boolean
        cameraEnabled: boolean
    end

    record Metadata
        availability: ModelMetadata.Availability
        description: ModelMetadata.Description
        cost: ModelMetadata.Cost
        emissions: Emissions
        extent: Bounds
        landVehicle: LandVehicle | nil
        maintenance: ModelMetadata.Maintenance
        railVehicle: WheeledVehicle | nil
        roadVehicle: WheeledVehicle | nil
        waterVehicle: WaterVehicle | nil
        airVehicle: AirVehicle | nil
        soundConfig: ModelMetadata.SoundConfig
        swayingWaying: SwayingWaying | nil
        transportVehicle: TransportVehicle
    end

    -- Resource files use array vectors and include geometry, unlike the repository's Model type.
    record ModelFile
        boundingInfo: Bounds
        collider: Collider
        lods: {Lod}
        metadata: Metadata
        version: integer
    end

    CAPACITY_SCALE: integer
    MIN_CAPACITY: integer
    MAX_CAPACITY: integer
    DEFAULT_CAPACITY: integer
    MAX_SPEED_KMH: number
    ORIGINAL_UPKEEP_SCALE: number
    NORMAL_LOAD_SPEED: number
    FAST_LOAD_SPEED: number
    catalog: {VehicleSpec}
    isWagon: function(spec: VehicleSpec): boolean
    zeroEmissions: function(): Emissions
    make: function(kind: VehicleKind): ModelFile
end

global record GhostVehicleSettings
    enum CostBasis
        "auto"
        "free"
        "original"
    end

    enum EconomyMode
        "auto"
        "free"
        "free_upkeep"
        "free_purchase"
        "original"
    end

    record EconomyProfile
        mode: EconomyMode
        name: string
        purchase: CostBasis
        upkeep: CostBasis
    end

    enum SpeedMode
        "original"
        "standard"
        "slow"
        "fast"
        "standard_wagon"
    end

    record SpeedProfile
        mode: SpeedMode
        name: string
        multiplier: number
        limitWagon: boolean
    end

    enum Control
        "ComboBox"
        "CheckBox"
        "Slider"
    end

    record Parameter
        key: string
        name: string
        tooltip: string
        uiType: Control
        values: {string}
        defaultIndex: integer
    end

    record Config
        economy: EconomyProfile
        purchaseMultiplier: number
        upkeepMultiplier: number
        speed: SpeedProfile
        fastLoading: boolean
        capacities: {GhostVehicles.CapacityKey: integer}
    end

    economyProfiles: {EconomyProfile}
    speedProfiles: {SpeedProfile}
    parameters: {Parameter}
    parse: function(params: {string: number}): Config
    topSpeed: function(spec: GhostVehicles.VehicleSpec, profile: SpeedProfile): number
end

recordDef = false
