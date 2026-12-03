# Glossary

**Slice**
One part of a large SAP view that a single QTC replication task loads. Slices do not overlap. Together they equal the whole view.
_Avoid_: partition, chunk

**Slice table**
The RAW table that holds one slice, for example `BILLOFMATERIALS_01`.

**Combined object**
One object in the staging database that combines all slice tables of a view. Consumers read this object, never the slice tables.
_Avoid_: union view

**Raw database**
The `*_RAW` database. Only QTC loads data here. Data is not changed after landing.

**Staging database**
The `*_STAGING` database. It holds the combined object, in the schema that matches the raw schema.

**Load run**
One daily pass in which every slice task of a view loads. A load run is complete only when all its slice tasks have finished.
_Avoid_: batch, refresh

**Current position**
The content of the combined object after the last complete load run. Consumers never see a half-loaded position.

**Snapshot**
A full copy of the current position taken after the Monday load run and stamped with its date. One snapshot per week, kept as history.
_Avoid_: backup, weekly extract
