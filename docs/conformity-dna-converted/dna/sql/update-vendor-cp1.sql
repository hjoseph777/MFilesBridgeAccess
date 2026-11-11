MERGE VendorsCP1 AS target 
 USING ( 
     SELECT  
         '%PROPERTY_{PD.Cp1vendorid}%' AS VENDORID, 
         '%PROPERTY_{PD.Cp1vendorname}%' AS NAME1, 
         '%PROPERTY_{PD.Cp1vendoraddress}%' AS STREET1, 
          ' ' AS CITY1, 
         '%PROPERTY_{PD.VendorList}.PROPERTY_{PD.Dcoupeautomatique}%' AS AutoSplitEnabled   
 ) AS source 
 ON target.VENDORID = source.VENDORID 
 WHEN MATCHED THEN  
     UPDATE SET  
         NAME1 = source.NAME1, 
         STREET1 = source.STREET1, 
         CITY1 = source.CITY1, 
         AutoSplitEnabled = source.AutoSplitEnabled 
 WHEN NOT MATCHED THEN 
     INSERT (VENDORID, NAME1, STREET1, CITY1, AutoSplitEnabled) 
     VALUES (source.VENDORID, source.NAME1, source.STREET1, source.CITY1, source.AutoSplitEnabled);
