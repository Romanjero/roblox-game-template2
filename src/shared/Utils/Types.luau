--!strict

export type NotificationData = {
	Text: string,
	Color: string?,
	Duration: number?,
}

export type ServiceModule = {
	Priority: number?,
	Init: ((self: any) -> ())?,
	Start: ((self: any) -> ())?,
	Destroy: ((self: any) -> ())?,
	[string]: any,
}

export type WeightedEntry<T> = {
	Item: T,
	Weight: number,
}

return {}
