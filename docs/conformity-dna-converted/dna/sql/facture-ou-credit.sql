DECLARE @sous_total DECIMAL(10,2); 
 DECLARE @total DECIMAL(10,2); 
 DECLARE @creditdoc NVARCHAR(50); 
  
 -- Remplace ces variables par les valeurs dynamiques de ton système 
 SET @sous_total = %PROPERTY_{PD.Subtotal}%; 
 SET @total = %PROPERTY_{PD.Total}%; 
 SET @creditdoc = '%PROPERTY_{PD.Creditdoc}%'; 
  
 SELECT  
     @sous_total AS sous_total, 
    @total AS total, 
     @creditdoc AS creditdoc, 
     CASE 
         WHEN LOWER(@creditdoc) = 'credit' OR @sous_total < 0 OR  @total <0 THEN 'Crédit' 
         ELSE 'Facture' 
     END AS typedoc;
