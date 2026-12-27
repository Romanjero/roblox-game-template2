--!strict
export type Slot = number
export type Stamp = number

export type Config = {
	rate: number?,
	slots: number?,
	budget: number?,
	near: number?,
	mid: number?,
	far: number?,
	reuseDelay: number?,
	pool: boolean?,
	focus: ((player: Player) -> Vector3?)?,
	extrapCap: number?,
	hideAfter: number?,
	jitterK: number?,
	extraDelay: number?,
	slewUp: number?,
	slewDown: number?,
	renderPriority: number?,
	parent: Instance?,
	templates: Instance?,
	stats: boolean?,
	simulateLoss: number?,
	fields: { FieldSpec }?,
	shareSlack: number?,
	shareMin: number?,
	ownerSkip: boolean?,
	cullEvents: boolean?,
	cullMargin: number?,
	players: boolean?,
	ownerLead: number?,
	uploadBurst: number?,
	uploadEps: number?,
	uploadTurn: number?,
	uploadGap: number?,
	ahead: number?,
	aheadErr: number?,
	aheadSpan: number?,
	aheadUp: number?,
	aheadDown: number?,
	aheadRot: boolean?,
	warmup: number?,
	snapGap: number?,
	validate: Validator?,
}

export type FieldSpec = {
	name: string,
	bits: number,
	type: ("uint" | "int" | "bool" | "float")?,
	min: number?,
	max: number?,
}

export type RewindOptions = {
	keys: { any }?,
	origin: Vector3?,
	radius: number?,
	time: number?,
	includeOwn: boolean?,
}

export type Stats = {
	cpu: number,
	bytes: number,
	packets: number,
	ticks: number?,
	records: number?,
	keyframes: number?,
	deferred: number?,
	acks: number?,
	dropped: number?,
	junk: number?,
	frames: number?,
	extrap: number?,
	upBytes: number?,
	upPackets: number?,
	upRejected: number?,
	upStale: number?,
	upJunk: number?,
}

export type Entity = {
	id: number,
	slot: Slot,
	type: string,
	model: Instance?,
	part: BasePart?,
	owner: Player?,
	player: Player?,
	tag: any,
	paused: boolean,
	destroyed: boolean,
}

export type Validator = (entity: Entity, cframe: CFrame, velocity: Vector3, dt: number, last: CFrame) -> boolean | CFrame | nil

export type TypeConfig = {
	owner: ("server" | "client")?,
	primary: string?,
	template: string?,
	rate: number?,
	delay: number?,
	maxSpeed: number?,
	speedSlack: number?,
	validate: Validator?,
}

export type SpawnOptions = {
	owner: Player?,
	player: Player?,
	tag: any?,
	cframe: CFrame?,
}

export type SpawnHandler = (slot: Slot, kind: string, tag: any, entity: Entity?) -> any
export type DespawnHandler = (slot: Slot, model: Instance?, entity: Entity?) -> any
export type StateHandler = (slot: Slot, bits: number, model: Instance?) -> ()
export type TickHandler = (tick: number) -> ()
export type Disconnect = () -> ()

export type Quanta = {
	Version: string,
	IsServer: boolean,
	Codec: any,
	Fields: any,
	Configure: (config: Config) -> (),
	Start: (config: Config?) -> (),
	Destroy: () -> (),
	GetStats: () -> Stats,
	ServerTime: (clock: number?) -> number,
	Type: (name: string, config: TypeConfig?) -> TypeConfig,
	Spawn: (typeName: string, model: Instance?, options: SpawnOptions?) -> Entity,
	Despawn: (entity: Entity) -> (),
	SetOwner: (entity: Entity, player: Player?) -> Entity,
	Teleport: (entity: Entity, cframe: CFrame) -> (),
	Pause: (entity: Entity) -> (),
	Resume: (entity: Entity) -> (),
	Clear: (entity: Entity) -> (),
	GetFromPlayer: (player: Player) -> Entity?,
	GetFromModel: (model: Instance) -> Entity?,
	GetFromSlot: (slot: Slot) -> Entity?,
	GetEntities: () -> { Entity },
	GetAtTime: (key: Entity | any, serverTime: number) -> CFrame?,
	GetAtClock: (key: Entity | any, clock: number) -> CFrame?,
	HasHistory: (entity: Entity) -> boolean,
	HistorySize: (entity: Entity) -> number,
	Register: (key: any, kind: string, source: Instance?, tag: any?) -> Slot,
	Unregister: (key: any) -> (),
	Set: (key: any, cframe: CFrame, velocity: Vector3?) -> (),
	SetState: (key: any, bits: number) -> (),
	SlotOf: (key: any) -> Slot?,
	KeyOf: (slot: Slot) -> any,
	OnTick: (fn: TickHandler?) -> (),
	GetAt: (key: any, stamp: Stamp, player: Player?) -> CFrame?,
	GetAtSlot: (slot: Slot, stamp: Stamp, player: Player?) -> (number?, number?, number?, number?, number?, number?, number?),
	GetAtTimeSlot: (slot: Slot, time: number) -> (number?, number?, number?, number?, number?, number?, number?),
	TimeOfStamp: (stamp: Stamp) -> number?,
	ClockToTime: (clock: number) -> number,
	Rewind: (player: Player?, stamp: Stamp?, fn: () -> ...any, options: RewindOptions?) -> ...any,
	SetField: (key: Entity | any, name: string, value: any) -> (),
	ReadField: (key: Entity | any, name: string) -> any,
	SetPriority: (entity: Entity | Slot, weight: number) -> (),
	SetRule: (entity: Entity | Slot, rule: ((Player) -> boolean) | Player | { Player } | { include: { Player } } | { exclude: { Player } } | false | nil) -> (),
	Allows: (entity: Entity | Slot, player: Player) -> boolean,
	GetField: (bits: number, name: string) -> any,
	PutField: (bits: number, name: string, value: any) -> number,
	OnSpawn: (fn: SpawnHandler?) -> Disconnect,
	OnDespawn: (fn: DespawnHandler?) -> Disconnect,
	OnState: (fn: StateHandler?) -> (),
	GetModel: (slot: Slot | Entity) -> Instance?,
	GetTag: (slot: Slot | Entity) -> any,
	SlotOfModel: (model: Instance) -> Slot?,
	GetStamp: (slot: Slot | Entity) -> Stamp?,
	GetPose: (slot: Slot | Entity) -> (number, number, number, number, number, number, number),
	GetRenderTime: () -> number,
	Slots: () -> { Slot },
	GetViewTime: (clock: number?, slot: (Slot | Entity)?) -> number?,
	GetTiming: () -> (number, number, number, number, number, number),
	IsCulled: (slot: Slot | Entity) -> boolean,
	Debug: (iris: any?) -> Disconnect,
}

return nil
